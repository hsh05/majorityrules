package app.majority.receipts;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** In-memory OCR jobs. Finished jobs are dropped after {@link #TTL} so memory stays bounded. */
@Service
public class JobService {
    static final Duration TTL = Duration.ofMinutes(15);
    private static final Logger log = LoggerFactory.getLogger(JobService.class);

    private record Entry(Dto.JobView view, Instant updated) {}

    private final Map<String, Entry> jobs = new ConcurrentHashMap<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(2);
    private final ReceiptExtractor extractor;

    public JobService(ReceiptExtractor extractor) {
        this.extractor = extractor;
    }

    public String submit(byte[] image) {
        String id = UUID.randomUUID().toString();
        put(id, new Dto.JobView("PENDING", null, null));
        pool.submit(() -> {
            try {
                put(id, new Dto.JobView("DONE", extractor.extract(image), null));
            } catch (Exception e) {
                log.error("Receipt job {} failed", id, e);
                put(id, new Dto.JobView("FAILED", null, failureMessage(e)));
            }
        });
        return id;
    }

    public Dto.JobView get(String id) {
        Entry e = jobs.get(id);
        return e == null ? null : e.view();
    }

    private void put(String id, Dto.JobView v) {
        jobs.put(id, new Entry(v, Instant.now()));
    }

    @Scheduled(fixedRate = 60_000)
    void evictOld() {
        Instant cutoff = Instant.now().minus(TTL);
        jobs.entrySet().removeIf(e -> e.getValue().updated().isBefore(cutoff));
    }

    /** A message the user can act on, without leaking internals. */
    static String failureMessage(Exception e) {
        String m = String.valueOf(e.getMessage());
        if (m.contains("Cannot run program")) {
            return "Text recognition is not available on the server right now.";
        }
        return "Could not read this receipt. Try a sharper, well-lit photo.";
    }
}
