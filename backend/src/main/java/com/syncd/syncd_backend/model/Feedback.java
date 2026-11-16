package com.syncd.syncd_backend.model;

import jakarta.persistence.*;
import java.time.LocalDateTime;

/** Feedback (kind FEEDBACK, with a 1-5 rating) or a bug report (kind BUG, with a subject). */
@Entity
@Table(name = "feedback")
public class Feedback {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @Column(nullable = false)
    private String username;
    @Column(nullable = false)
    private String kind;
    private Integer rating;
    private String subject;
    @Column(length = 4000)
    private String message;
    private String device;
    private LocalDateTime createdAt;

    public Feedback() {}

    public Long getId() { return id; }
    public String getUsername() { return username; }
    public String getKind() { return kind; }
    public Integer getRating() { return rating; }
    public String getSubject() { return subject; }
    public String getMessage() { return message; }
    public String getDevice() { return device; }
    public LocalDateTime getCreatedAt() { return createdAt; }

    public void setId(Long id) { this.id = id; }
    public void setUsername(String username) { this.username = username; }
    public void setKind(String kind) { this.kind = kind; }
    public void setRating(Integer rating) { this.rating = rating; }
    public void setSubject(String subject) { this.subject = subject; }
    public void setMessage(String message) { this.message = message; }
    public void setDevice(String device) { this.device = device; }
    public void setCreatedAt(LocalDateTime createdAt) { this.createdAt = createdAt; }
}
