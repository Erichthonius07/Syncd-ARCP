package com.syncd.syncd_backend.model;

import jakarta.persistence.*;
import java.time.LocalDateTime;

/** A game (Android app) a user added to their Sync'd library. */
@Entity
@Table(name = "user_games",
        uniqueConstraints = @UniqueConstraint(columnNames = {"username", "packageName"}))
public class UserGame {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @Column(nullable = false)
    private String username;
    @Column(nullable = false)
    private String packageName;
    @Column(nullable = false)
    private String name;
    private LocalDateTime addedAt;

    public UserGame() {}

    public UserGame(String username, String packageName, String name) {
        this.username = username;
        this.packageName = packageName;
        this.name = name;
        this.addedAt = LocalDateTime.now();
    }

    public Long getId() { return id; }
    public String getUsername() { return username; }
    public String getPackageName() { return packageName; }
    public String getName() { return name; }
    public LocalDateTime getAddedAt() { return addedAt; }

    public void setId(Long id) { this.id = id; }
    public void setUsername(String username) { this.username = username; }
    public void setPackageName(String packageName) { this.packageName = packageName; }
    public void setName(String name) { this.name = name; }
    public void setAddedAt(LocalDateTime addedAt) { this.addedAt = addedAt; }
}
