package app.majority.receipts;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.util.Map;

@RestController
@CrossOrigin(origins = "*")
public class ReceiptController {
    private final JobService jobs;
    private final SplitService splitter;

    public ReceiptController(JobService jobs, SplitService splitter) {
        this.jobs = jobs;
        this.splitter = splitter;
    }

    @GetMapping("/health")
    public String health() {
        return "ok";
    }

    @PostMapping("/api/receipts")
    public ResponseEntity<Map<String, String>> upload(@RequestParam("image") MultipartFile image)
            throws IOException {
        if (image.isEmpty()) throw new IllegalArgumentException("Empty image");
        String type = image.getContentType();
        if (type == null || !type.startsWith("image/")) type = "image/jpeg";
        String id = jobs.submit(image.getBytes(), type);
        return ResponseEntity.status(HttpStatus.ACCEPTED).body(Map.of("id", id));
    }

    @GetMapping("/api/receipts/{id}")
    public ResponseEntity<Dto.JobView> status(@PathVariable String id) {
        Dto.JobView v = jobs.get(id);
        return v == null ? ResponseEntity.notFound().build() : ResponseEntity.ok(v);
    }

    @PostMapping("/api/receipts/split")
    public Dto.SplitResponse split(@RequestBody Dto.SplitRequest req) {
        return splitter.split(req);
    }

    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<String> badRequest(IllegalArgumentException e) {
        return ResponseEntity.badRequest().body(e.getMessage());
    }
}