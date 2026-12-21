package app.majority.receipts;

import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class SplitServiceTest {
    private final SplitService svc = new SplitService();

    private static long total(Dto.SplitResponse r) {
        return r.people().stream().mapToLong(Dto.PersonShare::totalCents).sum();
    }

    @Test
    void allocateAlwaysSumsToTotal() {
        long[] parts = SplitService.allocate(100, new long[]{1, 1, 1});
        assertThat(Arrays.stream(parts).sum()).isEqualTo(100);
        assertThat(parts).containsExactlyInAnyOrder(34, 33, 33);
    }

    @Test
    void allocateHandlesNegativeTotals() {
        long[] parts = SplitService.allocate(-100, new long[]{1, 1, 1});
        assertThat(Arrays.stream(parts).sum()).isEqualTo(-100);
    }

    @Test
    void allocateWithZeroWeightsSplitsEvenly() {
        assertThat(SplitService.allocate(10, new long[]{0, 0})).containsExactly(5, 5);
    }

    @Test
    void evenSplitIncludesTaxAndTip() {
        var req = new Dto.SplitRequest("EVEN", 3, List.of(),
                List.of(new Dto.SplitItem(1000, List.of()), new Dto.SplitItem(1001, List.of())),
                157, 300);
        var res = svc.split(req);
        assertThat(res.people()).hasSize(3);
        assertThat(res.people().get(0).name()).isEqualTo("Person 1");
        assertThat(total(res)).isEqualTo(1000 + 1001 + 157 + 300);
    }

    @Test
    void itemSplitSharesTaxByWhatEachPersonOrdered() {
        var req = new Dto.SplitRequest("ITEMS", null, List.of("Ann", "Bo"),
                List.of(new Dto.SplitItem(3000, List.of(0)), new Dto.SplitItem(1000, List.of(1)),
                        new Dto.SplitItem(999, List.of(0, 1))),
                400, 0);
        var res = svc.split(req);
        var ann = res.people().get(0);
        var bo = res.people().get(1);
        assertThat(ann.subtotalCents() + bo.subtotalCents()).isEqualTo(4999);
        assertThat(ann.taxCents()).isGreaterThan(bo.taxCents());
        assertThat(total(res)).isEqualTo(4999 + 400);
    }

    @Test
    void rejectsUnassignedItemsAndBadIndexes() {
        assertThatThrownBy(() -> svc.split(new Dto.SplitRequest("ITEMS", null, List.of("A"),
                List.of(new Dto.SplitItem(100, List.of())), 0, 0)))
                .isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(() -> svc.split(new Dto.SplitRequest("ITEMS", null, List.of("A"),
                List.of(new Dto.SplitItem(100, List.of(3))), 0, 0)))
                .isInstanceOf(IllegalArgumentException.class);
    }
}
