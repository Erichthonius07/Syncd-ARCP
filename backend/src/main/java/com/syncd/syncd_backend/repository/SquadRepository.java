package com.syncd.syncd_backend.repository;

import com.syncd.syncd_backend.model.Squad;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface SquadRepository extends JpaRepository<Squad, Long> {
    @Query("select distinct s from Squad s join s.members m where m = :username order by s.id")
    List<Squad> findByMember(@Param("username") String username);
}
