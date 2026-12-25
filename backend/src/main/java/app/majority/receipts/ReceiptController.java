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

    public ReceiptController(JobService jobs) {
        this.jobs = jobs;
    }

    @GetMapping("/health")
    public String health() {
        return "ok";
    }

    @PostMapping("/api/receipts")
    public ResponseEntity<Map<String, String>> upload(@RequestParam("image") MultipartFile image)
            throws IOException {
        if (image.isEmpty()) throw new IllegalArgumentException("Empty image");
        String id = jobs.submit(image.getBytes());
        return ResponseEntity.status(HttpStatus.ACCEPTED).body(Map.of("id", id));
    }

    @GetMapping("/api/receipts/{id}")
    public ResponseEntity<Dto.JobView> status(@PathVariable String id) {
        Dto.JobView v = jobs.get(id);
        return v == null ? ResponseEntity.notFound().build() : ResponseEntity.ok(v);
    }

    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<String> badRequest(IllegalArgumentException e) {
        return ResponseEntity.badRequest().body(e.getMessage());
    }
}