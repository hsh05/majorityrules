package app.majority.receipts;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

@Service
public class JobService {
    private static final Logger log = LoggerFactory.getLogger(JobService.class);
    private final Map<String, Dto.JobView> jobs = new ConcurrentHashMap<>();
    private final ExecutorService pool = Executors.newFixedThreadPool(2);
    private final ReceiptExtractor extractor;

    public JobService(ReceiptExtractor extractor) {
        this.extractor = extractor;
    }

    public String submit(byte[] image, String contentType) {
        String id = UUID.randomUUID().toString();
        jobs.put(id, new Dto.JobView("PENDING", null, null));
        pool.submit(() -> {
            try {
                jobs.put(id, new Dto.JobView("DONE", extractor.extract(image, contentType), null));
            } catch (Exception e) {
                log.error("Receipt job {} failed", id, e);
                jobs.put(id, new Dto.JobView("FAILED", null, "Could not read this receipt."));
            }
        });
        return id;
    }

    public Dto.JobView get(String id) {
        return jobs.get(id);
    }
}
