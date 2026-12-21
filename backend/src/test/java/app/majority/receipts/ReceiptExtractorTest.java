package app.majority.receipts;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

class ReceiptExtractorTest {
    private final ReceiptExtractor extractor = new ReceiptExtractor();

    @Test
    void parsesItemsTotalsAndSkipsPaymentLines() {
        String ocr = """
                CORNER CAFE
                Flat White        4.50
                Bagel w/ cream cheese  6,25
                Subtotal         10.75
                Tax               0.86
                Total            11.61
                VISA             11.61
                """;
        Dto.Receipt r = extractor.parseText(ocr);
        assertThat(r.merchant()).isEqualTo("CORNER CAFE");
        assertThat(r.items()).extracting(Dto.Item::priceCents).containsExactly(450L, 625L);
        assertThat(r.subtotalCents()).isEqualTo(1075);
        assertThat(r.taxCents()).isEqualTo(86);
        assertThat(r.totalCents()).isEqualTo(1161);
    }

    @Test
    void fillsMissingSubtotalAndTotal() {
        Dto.Receipt r = extractor.parseText("Shop\nTea 2.00\nCake 3.00\n");
        assertThat(r.subtotalCents()).isEqualTo(500);
        assertThat(r.totalCents()).isEqualTo(500);
    }
}
