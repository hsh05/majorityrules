package app.majority.receipts;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;

import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

@Service
public class ReceiptExtractor {
    private static final Logger log = LoggerFactory.getLogger(ReceiptExtractor.class);
    private static final ObjectMapper MAPPER = new ObjectMapper();
    private static final Pattern LINE =
            Pattern.compile("^(.*?)[\\s.]*[$€£]?\\s*(-?\\d{1,6}[.,]\\d{2})\\s*[A-Za-z]?$");

    private static final String PROMPT = """
            You read receipt photos. Reply with JSON only, in this shape:
            {"merchant": string, "items": [{"name": string, "price": number}],
             "subtotal": number, "tax": number, "tip": number, "total": number}
            "price" is the full line total for that item (quantity already applied), as a decimal number.
            Do not include subtotal, tax, tip or total as items. Use 0 for anything not printed.""";

    private final RestClient http = RestClient.create();
    private final String apiKey;
    private final String model;

    public ReceiptExtractor(@Value("${openai.api-key:}") String apiKey,
                            @Value("${openai.model:gpt-4o-mini}") String model) {
        this.apiKey = apiKey;
        this.model = model;
    }

    public Dto.Receipt extract(byte[] image, String contentType) throws Exception {
        if (apiKey != null && !apiKey.isBlank()) {
            try {
                return viaOpenAi(image, contentType);
            } catch (Exception e) {
                log.warn("OpenAI extraction failed, falling back to Tesseract: {}", e.getMessage());
            }
        }
        return parseText(runTesseract(image));
    }

    // ---- OpenAI ---------------------------------------------------------

    private Dto.Receipt viaOpenAi(byte[] image, String contentType) throws Exception {
        String dataUrl = "data:" + contentType + ";base64," + Base64.getEncoder().encodeToString(image);
        Map<String, Object> body = Map.of(
                "model", model,
                "response_format", Map.of("type", "json_object"),
                "messages", List.of(
                        Map.of("role", "system", "content", PROMPT),
                        Map.of("role", "user", "content", List.of(
                                Map.of("type", "text", "text", "Extract this receipt."),
                                Map.of("type", "image_url", "image_url", Map.of("url", dataUrl))))));
        String resp = http.post()
                .uri("https://api.openai.com/v1/chat/completions")
                .header("Authorization", "Bearer " + apiKey)
                .contentType(MediaType.APPLICATION_JSON)
                .body(body)
                .retrieve()
                .body(String.class);
        JsonNode j = MAPPER.readTree(MAPPER.readTree(resp).at("/choices/0/message/content").asText());

        List<Dto.Item> items = new ArrayList<>();
        for (JsonNode n : j.path("items")) {
            items.add(new Dto.Item(n.path("name").asText("Item"), cents(n.path("price").asDouble())));
        }
        return finish(j.path("merchant").asText("Receipt"), items,
                cents(j.path("subtotal").asDouble()), cents(j.path("tax").asDouble()),
                cents(j.path("tip").asDouble()), cents(j.path("total").asDouble()));
    }

    // ---- Tesseract ------------------------------------------------------

    private String runTesseract(byte[] image) throws Exception {
        Path f = Files.createTempFile("receipt", ".img");
        try {
            Files.write(f, image);
            Process p = new ProcessBuilder("tesseract", f.toString(), "stdout", "--psm", "6")
                    .redirectError(ProcessBuilder.Redirect.DISCARD)
                    .start();
            String out = new String(p.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
            if (!p.waitFor(60, TimeUnit.SECONDS)) {
                p.destroyForcibly();
                throw new IllegalStateException("OCR timed out");
            }
            return out;
        } finally {
            Files.deleteIfExists(f);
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
        return BigDecimal.valueOf(v).movePointRight(2).setScale(0, java.math.RoundingMode.HALF_UP).longValue();
    }
}