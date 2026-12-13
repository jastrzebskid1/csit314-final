package edu.csit314.webapp;

import java.sql.DatabaseMetaData;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.jdbc.core.ConnectionCallback;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {

    private final JdbcTemplate jdbc;

    public HelloController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping("/")
    public String hello() {
        return "Hello World from the CSIT 314 final project!";
    }

    /** Proves the app is talking to a real database: returns the DB product, version and current time. */
    @GetMapping("/db")
    public Map<String, Object> db() {
        Map<String, Object> result = new LinkedHashMap<>();
        jdbc.execute((ConnectionCallback<Void>) con -> {
            DatabaseMetaData meta = con.getMetaData();
            result.put("product", meta.getDatabaseProductName());   // "MySQL" in Kubernetes
            result.put("version", meta.getDatabaseProductVersion());
            result.put("url", meta.getURL());
            result.put("user", meta.getUserName());
            return null;
        });
        result.put("serverTime", jdbc.queryForObject("SELECT CURRENT_TIMESTAMP", String.class));
        result.put("messageCount", jdbc.queryForObject("SELECT COUNT(*) FROM messages", Long.class));
        return result;
    }
}
