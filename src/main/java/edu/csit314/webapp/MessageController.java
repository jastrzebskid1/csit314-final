package edu.csit314.webapp;

import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/** Small API that writes to and reads from the "messages" table. */
@RestController
@RequestMapping("/api/messages")
public class MessageController {

    private static final RowMapper<Message> ROW = (rs, i) -> new Message(
            rs.getLong("id"), rs.getString("content"), rs.getTimestamp("created_at").toLocalDateTime());

    private final JdbcTemplate jdbc;

    public MessageController(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @GetMapping
    public List<Message> list() {
        return jdbc.query("SELECT id, content, created_at FROM messages ORDER BY id", ROW);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public Message create(@RequestBody Map<String, String> body) {
        String content = body.get("content");
        if (content == null || content.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "content is required");
        }
        GeneratedKeyHolder key = new GeneratedKeyHolder();
        jdbc.update(con -> {
            var ps = con.prepareStatement("INSERT INTO messages (content) VALUES (?)", new String[] {"id"});
            ps.setString(1, content);
            return ps;
        }, key);
        long id = key.getKey().longValue();
        return jdbc.queryForObject("SELECT id, content, created_at FROM messages WHERE id = ?", ROW, id);
    }
}
