package com.syncd.syncd_backend.repository;

import com.syncd.syncd_backend.model.Feedback;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface FeedbackRepository extends JpaRepository<Feedback, Long> {
    List<Feedback> findByUsernameOrderByCreatedAtDesc(String username);
}
