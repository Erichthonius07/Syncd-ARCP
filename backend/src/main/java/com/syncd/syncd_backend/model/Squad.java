package com.syncd.syncd_backend.model;

import jakarta.persistence.*;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

/** A saved group of up to 4 players (creator included) to start games with. */
@Entity
@Table(name = "squads")
public class Squad {
    public static final int MAX_MEMBERS = 4;

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @Column(nullable = false)
    private String name;
    @Column(nullable = false)
    private String creator;
    @ElementCollection(fetch = FetchType.EAGER)
    @CollectionTable(name = "squad_members", joinColumns = @JoinColumn(name = "squad_id"))
    @OrderColumn(name = "position")
    @Column(name = "username")
    private List<String> members = new ArrayList<>();
    private LocalDateTime createdAt;

    public Squad() {}

    public Squad(String name, String creator) {
        this.name = name;
        this.creator = creator;
        this.createdAt = LocalDateTime.now();
        this.members.add(creator);
    }

    public Long getId() { return id; }
    public String getName() { return name; }
    public String getCreator() { return creator; }
    public List<String> getMembers() { return members; }
    public LocalDateTime getCreatedAt() { return createdAt; }

    public void setId(Long id) { this.id = id; }
    public void setName(String name) { this.name = name; }
    public void setCreator(String creator) { this.creator = creator; }
    public void setMembers(List<String> members) { this.members = members; }
    public void setCreatedAt(LocalDateTime createdAt) { this.createdAt = createdAt; }
}
