package app.majority.receipts;

import java.util.List;

public class Dto {
    private Dto() {}

    public record Item(String name, long priceCents) {}

    public record Receipt(String merchant, List<Item> items,
                          long subtotalCents, long taxCents, long tipCents, long totalCents) {}

    public record JobView(String status, Receipt result, String error) {}

    public record SplitItem(long priceCents, List<Integer> assignedTo) {}

    public record SplitRequest(String mode, Integer evenCount, List<String> people,
                               List<SplitItem> items, long taxCents, long tipCents) {}

    public record PersonShare(String name, long subtotalCents, long taxCents,
                              long tipCents, long totalCents) {}

    public record SplitResponse(List<PersonShare> people) {}
}
