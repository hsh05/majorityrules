package app.majority.receipts;

import java.util.List;

public class Dto {
    private Dto() {}

    public record Item(String name, long priceCents) {}

    public record Receipt(String merchant, List<Item> items,
                          long subtotalCents, long taxCents, long tipCents, long totalCents) {}

    public record JobView(String status, Receipt result, String error) {}
}
