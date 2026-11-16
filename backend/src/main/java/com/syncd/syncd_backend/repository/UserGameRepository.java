package com.syncd.syncd_backend.repository;

import com.syncd.syncd_backend.model.UserGame;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

public interface UserGameRepository extends JpaRepository<UserGame, Long> {
    List<UserGame> findByUsernameOrderByNameAsc(String username);
    Optional<UserGame> findByUsernameAndPackageName(String username, String packageName);
    @Transactional
    long deleteByUsernameAndPackageName(String username, String packageName);
}
