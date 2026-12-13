package edu.csit314.webapp;

import java.time.LocalDateTime;

public record Message(Long id, String content, LocalDateTime createdAt) {
}
