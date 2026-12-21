package app.majority.receipts;

import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.stream.IntStream;

@Service
public class SplitService {
    public Dto.SplitResponse split(Dto.SplitRequest r) {
        boolean even = "EVEN".equalsIgnoreCase(r.mode());
        List<Dto.SplitItem> items = r.items() == null ? List.of() : r.items();

        List<String> names;
        if (even) {
            int n = Math.max(1, r.evenCount() == null ? 1 : r.evenCount());
            names = IntStream.rangeClosed(1, n).mapToObj(i -> "Person " + i).toList();
        } else {
            names = r.people() == null ? List.of() : r.people();
        }
        int n = names.size();
        if (n == 0) throw new IllegalArgumentException("Add at least one person.");

        long[] sub = new long[n];
        if (even) {
            long total = items.stream().mapToLong(Dto.SplitItem::priceCents).sum();
            sub = allocate(total, ones(n));
        } else {
            for (Dto.SplitItem item : items) {
                List<Integer> who = item.assignedTo() == null ? List.of()
                        : item.assignedTo().stream().distinct().toList();
                if (who.isEmpty()) throw new IllegalArgumentException("Every item needs at least one person.");
                long[] parts = allocate(item.priceCents(), ones(who.size()));
                for (int k = 0; k < who.size(); k++) {
                    int idx = who.get(k);
                    if (idx < 0 || idx >= n) throw new IllegalArgumentException("Bad person index " + idx);
                    sub[idx] += parts[k];
                }
            }
        }

        long[] tax = allocate(r.taxCents(), sub);
        long[] tip = allocate(r.tipCents(), sub);

        List<Dto.PersonShare> out = new ArrayList<>();
        for (int i = 0; i < n; i++) {
            out.add(new Dto.PersonShare(names.get(i), sub[i], tax[i], tip[i], sub[i] + tax[i] + tip[i]));
        }
        return new Dto.SplitResponse(out);
    }

    private static long[] ones(int n) {
        long[] w = new long[n];
        Arrays.fill(w, 1);
        return w;
    }

    /**
     * Splits {@code total} cents in proportion to {@code weights} (largest-remainder
     * method), so the parts always sum to exactly {@code total}. Negative totals,
     * like a discount, are split the same way with the sign flipped.
     */
    static long[] allocate(long total, long[] weights) {
        if (total < 0) {
            long[] pos = allocate(-total, weights);
            for (int i = 0; i < pos.length; i++) pos[i] = -pos[i];
            return pos;
        }
        int n = weights.length;
        long sum = Arrays.stream(weights).sum();
        if (sum == 0) {
            weights = ones(n);
            sum = n;
        }
        long[] out = new long[n];
        long[] rem = new long[n];
        long assigned = 0;
        for (int i = 0; i < n; i++) {
            out[i] = total * weights[i] / sum;
            rem[i] = total * weights[i] % sum;
            assigned += out[i];
        }
        long left = total - assigned;
        Integer[] order = IntStream.range(0, n).boxed().toArray(Integer[]::new);
        final long[] remF = rem;
        Arrays.sort(order, Comparator.comparingLong((Integer i) -> remF[i]).reversed());
        for (int k = 0; k < left; k++) out[order[k]]++;
        return out;
    }
}