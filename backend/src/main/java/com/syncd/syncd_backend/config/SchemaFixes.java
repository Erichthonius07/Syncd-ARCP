package com.syncd.syncd_backend.config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

/**
 * Small one-off fixes that ddl-auto=update can't do on an existing database
 * (it never changes a column's type or length).
 */
@Component
public class SchemaFixes implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(SchemaFixes.class);
    private final JdbcTemplate jdbc;

    public SchemaFixes(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public void run(ApplicationArguments args) {
        // Chat messages up to 2000 characters (old tables have varchar(255)).
        try {
            jdbc.execute("ALTER TABLE messages ALTER COLUMN content TYPE varchar(2000)");
        } catch (Exception e) {
            log.debug("messages.content resize skipped: {}", e.getMessage());
        }
    }
}
