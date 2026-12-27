package com.bigosoft.paperprompter;

import static org.junit.Assert.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.function.Consumer;
import org.json.JSONObject;
import org.junit.Test;

public final class MacDeliveryTest {
  private static final String ID = "CD10F544-A726-4D0D-A3C8-DB577C86E280";

  @Test public void messageKeepsTheReferenceWithTheNoteAndScript() throws Exception {
    byte[] body = MacDelivery.message(ID, "Title", "  https://example.org/a?b=c#d ",
        "A\nاردو 🎬", "# HOOK: First");
    JSONObject actual = new JSONObject(new String(body, StandardCharsets.UTF_8));
    assertEquals(1, actual.getInt("version"));
    assertEquals(ID, actual.getString("id"));
    assertEquals("Title", actual.getString("title"));
    assertEquals("https://example.org/a?b=c#d", actual.getString("source"));
    assertEquals("A\nاردو 🎬", actual.getString("notes"));
    assertEquals("# HOOK: First", actual.getString("script"));
    assertEquals(6, actual.length());
  }

  @Test public void standaloneLinksNotesAndScriptsAreAllowed() throws Exception {
    MacDelivery.message(ID, "", "https://example.org", "", "");
    MacDelivery.message(ID, "", "", "note", "");
    MacDelivery.message(ID, "", "", "", "script");
    MacDelivery.message(ID, "", "", "é".repeat(262144), "");
  }

  @Test public void rejectOversizedEmptyOrUnusableItems() {
    for (String source : Arrays.asList("", "file:///private", "https://user:pass@example.org",
        "http://", "javascript:alert(1)", "https://example.org/" + "x".repeat(8192))) {
      assertThrows(Exception.class, () -> MacDelivery.message(ID, "title", source, " ", "\n"));
    }
    for (String bad : Arrays.asList("a\0b", "\uD800", "\u00a0\u0085\u200b", "\u3000")) {
      assertThrows(Exception.class, () -> MacDelivery.message(ID, "", "", bad, ""));
      assertThrows(Exception.class, () ->
          MacDelivery.message(ID, "", "https://example.org/" + bad, "ok", ""));
    }
    assertThrows(Exception.class, () -> MacDelivery.message(ID, "bad\0", "", "ok", ""));
    assertThrows(Exception.class, () -> MacDelivery.message(ID, "", "", "ok", "\0"));
    assertThrows(Exception.class, () -> MacDelivery.message(ID, "", "", "é".repeat(262145), ""));
    assertThrows(Exception.class, () -> MacDelivery.message(ID, "x".repeat(2049), "", "ok", ""));
    assertThrows(Exception.class, () -> MacDelivery.message(ID, "", "", "ok", "x".repeat(524289)));
    assertThrows(Exception.class, () ->
        MacDelivery.message(ID, "", "", "x".repeat(524288), "y".repeat(524288)));
  }

  @Test public void onlyASavedReceiptForThisExactItemCanRemoveIt() throws Exception {
    String saved = "{\"version\":1,\"id\":\"" + ID.toLowerCase(Locale.ROOT) + "\",\"status\":\"saved\"}";
    MacDelivery.checkReceipt(saved.getBytes(StandardCharsets.UTF_8), ID);
    assertThrows(Exception.class,
        () -> MacDelivery.checkReceipt(saved.getBytes(StandardCharsets.UTF_8), UUID.randomUUID().toString()));
    for (String invalid : Arrays.asList("{}", "malformed", saved.replace("saved", "queued"),
        saved.replace(":1,", ":2,"), saved.replace(":1,", ":\"1\","))) {
      assertThrows(Exception.class,
          () -> MacDelivery.checkReceipt(invalid.getBytes(StandardCharsets.UTF_8), ID));
    }
  }

  @Test public void concurrentActivityAndJobGetOneAttemptAndAllCallbacks() {
    MacDelivery.Batch batch = new MacDelivery.Batch();
    List<String> responses = new ArrayList<>();
    assertTrue(batch.join(responses::add));
    batch.start();
    assertFalse(batch.join(responses::add));
    batch.changed();  // Another send arrived during the first network request.
    assertFalse(batch.join(responses::add));
    assertNull(batch.finish());
    batch.start();
    List<Consumer<String>> completed = batch.finish();
    assertTrue(batch.join(responses::add));  // A late arrival starts a fresh batch.
    for (Consumer<String> callback : completed) callback.accept("saved");
    assertEquals(Arrays.asList("saved", "saved", "saved"), responses);
    batch.start();
    assertEquals(1, batch.finish().size());
  }
}
