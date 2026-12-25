package com.ossature.interviewer.db;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.UUID;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIf;

/**
 * V12: the read-only role behind the Grafana product dashboard. It must be able to compute the three
 * headline metrics (activation, completion, 7-day return) and must be unable to read anything personal,
 * write anything, or reach any other table - tested against a real Postgres, since column grants and
 * row-level security cannot be tested against a mock.
 */
@EnabledIf("com.ossature.interviewer.db.ScratchDatabase#available")
class AnalyticsRoleTest {

    static ScratchDatabase db;
    static final UUID USER = UUID.randomUUID();

    @BeforeAll
    static void setUp() throws Exception {
        db = ScratchDatabase.create();
        try (Connection c = db.owner(); Statement s = c.createStatement()) {
            s.execute("INSERT INTO users(id,email,display_name,password_hash) VALUES ('" + USER + "','private@example.com','Private Name','secret-hash')");
            s.execute("INSERT INTO interview_sessions(user_id,question_id,state,debrief,ended_at) "
                    + "SELECT '" + USER + "', id, 'ENDED', '{\"strengths\":[\"private feedback\"]}', now() FROM questions LIMIT 1");
        }
    }

    @AfterAll
    static void tearDown() {
        if (db != null) {
            db.close();
        }
    }

    private static long scalar(Connection c, String sql) throws SQLException {
        try (Statement s = c.createStatement(); ResultSet rs = s.executeQuery(sql)) {
            rs.next();
            return rs.getLong(1);
        }
    }

    @Test
    void canComputeTheHeadlineMetricsFromAggregates() throws Exception {
        try (Connection c = db.analytics()) {
            assertThat(scalar(c, "SELECT count(*) FROM users")).isEqualTo(1);
            assertThat(scalar(c, "SELECT count(*) FROM interview_sessions WHERE ended_at IS NOT NULL")).isEqualTo(1);
            assertThat(scalar(c, "SELECT count(*) FROM users u WHERE EXISTS "
                    + "(SELECT 1 FROM interview_sessions s WHERE s.user_id = u.id AND s.started_at >= u.created_at)")).isEqualTo(1);
        }
    }

    @Test
    void cannotReadAnythingPersonal() throws Exception {
        try (Connection c = db.analytics(); Statement s = c.createStatement()) {
            for (String column : new String[] {"email", "display_name", "password_hash"}) {
                assertThatThrownBy(() -> s.executeQuery("SELECT " + column + " FROM users"))
                        .as("users." + column).isInstanceOf(SQLException.class).hasMessageContaining("permission denied");
            }
            for (String column : new String[] {"debrief", "final_diagram", "reference_solution"}) {
                assertThatThrownBy(() -> s.executeQuery("SELECT " + column + " FROM interview_sessions"))
                        .as("interview_sessions." + column).isInstanceOf(SQLException.class).hasMessageContaining("permission denied");
            }
            assertThatThrownBy(() -> s.executeQuery("SELECT * FROM users"))
                    .isInstanceOf(SQLException.class).hasMessageContaining("permission denied");
        }
    }

    @Test
    void cannotReachAnyOtherTable() throws Exception {
        try (Connection c = db.analytics(); Statement s = c.createStatement()) {
            for (String table : new String[] {"session_events", "interim_summaries", "questions", "refresh_tokens", "agent_sessions"}) {
                assertThatThrownBy(() -> s.executeQuery("SELECT count(*) FROM " + table))
                        .as(table).isInstanceOf(SQLException.class).hasMessageContaining("permission denied");
            }
        }
    }

    @Test
    void cannotWriteAnything() throws Exception {
        try (Connection c = db.analytics(); Statement s = c.createStatement()) {
            assertThatThrownBy(() -> s.execute("UPDATE users SET created_at = now()")).isInstanceOf(SQLException.class);
            assertThatThrownBy(() -> s.execute("DELETE FROM interview_sessions")).isInstanceOf(SQLException.class);
            assertThatThrownBy(() -> s.execute("INSERT INTO users(email,display_name) VALUES ('x@y.z','n')")).isInstanceOf(SQLException.class);
            // Even a statement the role could in principle be granted is refused: its sessions are read-only.
            assertThatThrownBy(() -> s.execute("CREATE TEMP TABLE t AS SELECT 1")).isInstanceOf(SQLException.class)
                    .hasMessageContaining("read-only");
        }
    }

    @Test
    void isNotPrivilegedAndIsTimeBoxed() throws Exception {
        try (Connection c = db.owner(); Statement s = c.createStatement();
             ResultSet rs = s.executeQuery("SELECT rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolconnlimit "
                     + "FROM pg_roles WHERE rolname = 'ossature_analytics'")) {
            assertThat(rs.next()).isTrue();
            assertThat(rs.getBoolean("rolsuper")).isFalse();
            assertThat(rs.getBoolean("rolbypassrls")).isFalse();
            assertThat(rs.getBoolean("rolcreaterole")).isFalse();
            assertThat(rs.getBoolean("rolcreatedb")).isFalse();
            assertThat(rs.getInt("rolconnlimit")).isEqualTo(5);
        }
        try (Connection c = db.analytics(); Statement s = c.createStatement();
             ResultSet rs = s.executeQuery("SHOW statement_timeout")) {
            rs.next();
            assertThat(rs.getString(1)).isEqualTo("15s");
        }
    }
}
