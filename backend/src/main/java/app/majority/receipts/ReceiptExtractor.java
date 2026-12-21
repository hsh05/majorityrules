package app.majority.receipts;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Free receipt reading with local Tesseract OCR. AI reading (OpenAI) happens on
 * the user's device with their own key, so this server never holds an API key.
 */
@Service
public class ReceiptExtractor {
    private static final Pattern LINE =
            Pattern.compile("^(.*?)[\\s.]*[$€£]?\\s*(-?\\d{1,6}[.,]\\d{2})\\s*[A-Za-z]?$");

    /** The tesseract command: a full path, or a name found on PATH. */
    @Value("${ocr.tesseract:tesseract}")
    String tesseract = "tesseract";

    public Dto.Receipt extract(byte[] image) throws Exception {
        return parseText(runTesseract(image));
    }

    // ---- Tesseract ------------------------------------------------------

    private String runTesseract(byte[] image) throws Exception {
        Path in = Files.createTempFile("receipt", ".img");
        Path out = Files.createTempFile("receipt", ".txt");
        try {
            Files.write(in, image);
            // Output goes to a file, not a pipe: reading a pipe would block until the
            // process exits, which would make the timeout below unreachable.
            Process p = new ProcessBuilder(tesseract, in.toString(), "stdout", "--psm", "6")
                    .redirectError(ProcessBuilder.Redirect.DISCARD)
                    .redirectOutput(out.toFile())
                    .start();
            if (!p.waitFor(60, TimeUnit.SECONDS)) {
                p.destroyForcibly();
                throw new IllegalStateException("OCR timed out");
            }
            if (p.exitValue() != 0) throw new IllegalStateException("OCR failed (exit " + p.exitValue() + ")");
            return Files.readString(out, StandardCharsets.UTF_8);
        } finally {
            Files.deleteIfExists(in);
            Files.deleteIfExists(out);
        }
    }

    Dto.Receipt parseText(String text) {
        String merchant = null;
        List<Dto.Item> items = new ArrayList<>();
        long subtotal = 0, tax = 0, tip = 0, total = 0;

        for (String raw : text.split("\\R")) {
            String line = raw.trim();
            if (line.isEmpty()) continue;
            String lowerLine = line.toLowerCase();

            if (merchant == null
                    && line.replaceAll("[^A-Za-z]", "").length() >= 3
                    && !lowerLine.matches(".*(receipt|chance|id #|see |save money).*")) {
                merchant = line;
            }

            Matcher m = LINE.matcher(line);
            if (!m.matches()) continue;
            String lower = m.group(1).toLowerCase();
            String name = m.group(1).trim().replaceAll("\\s*\\d{8,}\\s*$", "").trim();
            long value = cents(Double.parseDouble(m.group(2).replace(',', '.')));

            if (lower.contains("subtotal") || lower.contains("sub total")) subtotal = value;
            else if (lower.matches(".*\\b(tax|vat|gst)\\b.*")) tax = value;
            else if (lower.matches(".*\\b(tip|gratuity)\\b.*")) tip = value;
            else if (lower.contains("total")) total = value;
            else if (lower.matches(".*\\b(change|cash|visa|mastercard|card|balance|tender|tend|debit|credit|eft|paid|auth)\\b.*")) continue;
            else if (name.length() >= 2 && value > 0) items.add(new Dto.Item(name, value));
        }
        return finish(merchant == null ? "Receipt" : merchant, items, subtotal, tax, tip, total);
    }

    // ---- helpers --------------------------------------------------------

    private static Dto.Receipt finish(String merchant, List<Dto.Item> items,
                                      long subtotal, long tax, long tip, long total) {
        long sum = items.stream().mapToLong(Dto.Item::priceCents).sum();
        if (subtotal == 0) subtotal = sum;
        if (total == 0) total = subtotal + tax + tip;
        return new Dto.Receipt(merchant, items, subtotal, tax, tip, total);
    }

    private static long cents(double v) {
        return BigDecimal.valueOf(v).movePointRight(2).setScale(0, RoundingMode.HALF_UP).longValue();
    }
}