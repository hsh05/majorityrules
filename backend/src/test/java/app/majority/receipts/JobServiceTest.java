package app.majority.receipts;

import org.junit.jupiter.api.Test;

import java.io.IOException;

import static org.junit.jupiter.api.Assertions.assertEquals;

class JobServiceTest {

    @Test
    void missingTesseractGetsItsOwnMessage() {
        var e = new IOException("Cannot run program \"tesseract\": CreateProcess error=2");
        assertEquals("Text recognition is not available on the server right now.",
                JobService.failureMessage(e));
    }

    @Test
    void otherFailuresSuggestABetterPhoto() {
        assertEquals("Could not read this receipt. Try a sharper, well-lit photo.",
                JobService.failureMessage(new IllegalStateException("no items")));
    }
}
