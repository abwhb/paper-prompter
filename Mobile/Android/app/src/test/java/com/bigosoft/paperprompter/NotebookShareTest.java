package com.bigosoft.paperprompter;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;
import android.app.AlertDialog;
import android.content.Intent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import java.util.*;
import java.io.File;
import java.nio.file.Files;
import org.json.JSONObject;
import org.robolectric.util.ReflectionHelpers;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowAlertDialog;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class NotebookShareTest {
  private Intent share(String text) {
    return new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text);
  }

  private static <T extends TextView> T find(View v, Class<T> type, String title) {
    if (type.isInstance(v)) {
      T t = type.cast(v);
      if (title.contentEquals(t.getText()) || title.equals(String.valueOf(t.getHint()))) return t;
    }
    if (v instanceof ViewGroup) {
      ViewGroup g = (ViewGroup)v;
      for (int i=0; i<g.getChildCount(); i++) {
        T t = find(g.getChildAt(i), type, title);
        if (t != null) return t;
      }
    }
    return null;
  }

  @Test public void shareSheetParsesLinksAndKeepsAccompanyingNotes() throws Exception {
    try (ActivityController<Notebook> controller = Robolectric.buildActivity(Notebook.class,
        share("Compare this intro 🎬 https://www.instagram.com/reel/demo/?igsh=unused&keep=1")).setup()) {
      Notebook app = controller.get();
      View page = app.getWindow().getDecorView();
      assertEquals("https://www.instagram.com/reel/demo/?keep=1",
          find(page, EditText.class, "Paste a post or web link").getText().toString());
      assertEquals("Compare this intro 🎬",
          find(page, EditText.class, "Speak or write a note").getText().toString());
      assertEquals(View.GONE, find(page, Button.class, "Send to Mac").getVisibility());
      assertFalse(new MacDelivery(app).paired());
      assertEquals(0, new MacDelivery(app).pending());
      find(page, Button.class, "Pair Mac").performClick();
      AlertDialog setup = ShadowAlertDialog.getLatestAlertDialog();
      assertTrue(setup.isShowing());
      setup.getButton(AlertDialog.BUTTON_POSITIVE).performClick();
      shadowOf(android.os.Looper.getMainLooper()).idle();
      Intent intent = shadowOf(app).getNextStartedActivityForResult().intent;
      assertEquals("com.journeyapps.barcodescanner.CaptureActivity", intent.getComponent().getClassName());
      assertEquals(app.getPackageName(), intent.getComponent().getPackageName());
      app.onActivityResult(12, android.app.Activity.RESULT_OK, new Intent().putExtra("SCAN_RESULT","https://example.org"));
      assertFalse(new MacDelivery(app).paired());
    }
  }

  @Test public void secondSharePreservesPreviousEditsAndDoesNotSendAnything() throws Exception {
    try (ActivityController<Notebook> controller = Robolectric.buildActivity(Notebook.class,
        share("https://example.org/article")).setup()) {
      Notebook app = controller.get();
      View page = app.getWindow().getDecorView();
      find(page, EditText.class, "Speak or write a note").setText("An idea in اردو");
      app.onNewIntent(share("A note without a link"));
      assertEquals("", find(page, EditText.class, "Paste a post or web link").getText().toString());
      assertEquals("A note without a link", find(page, EditText.class, "Speak or write a note").getText().toString());
      Set<String> notes = new HashSet<>();
      for (File f : app.getFilesDir().listFiles((d, n) -> n.endsWith(".json")))
        notes.add(new JSONObject(new String(Files.readAllBytes(f.toPath()), java.nio.charset.StandardCharsets.UTF_8)).getString("notes"));
      assertTrue(notes.contains("An idea in اردو"));
      assertTrue(notes.contains("A note without a link"));
      assertEquals(0, new MacDelivery(app).pending());
    }
  }
  @Test public void researchAndTranscriptTravelTogetherOnlyWhenTheUserSends() throws Exception {
    // The editor and real encrypted queue run here. Substitute hardware keys and TCP.
    class PairedMac extends MacDelivery {
      SecretKey key;
      volatile JSONObject received;
      PairedMac() { super(RuntimeEnvironment.getApplication()); }
      @Override void importKey(String alias, byte[] raw) { key = new SecretKeySpec(raw, "AES"); }
      @Override void deleteKey(String alias) { key = null; }
      @Override SecretKey secret(String alias) { return key; }
      @Override String discover(String id) { return null; }
      @Override byte[] send(String host, SecretKey secret, byte[] frame) throws Exception {
        received = new JSONObject(new String(MacWire.open(secret, frame, MacWire.SEND), StandardCharsets.UTF_8));
        return new JSONObject().put("version", 1).put("id", received.getString("id"))
            .put("status", "saved").toString().getBytes(StandardCharsets.UTF_8);
      }
    }
    PairedMac mac = new PairedMac();
    mac.pair("SP1|192.168.1.4|" + "ab".repeat(16) + "|" + "ef".repeat(32));
    try (ActivityController<Notebook> controller = Robolectric.buildActivity(Notebook.class,
        share("Reference https://x.com/example/status/123?s=20")).setup()) {
      Notebook app = controller.get();
      ReflectionHelpers.setField(app, "mac", mac);
      View page = app.getWindow().getDecorView();
      assertTrue(app.acceptTranscript("Try the second opening."));
      assertTrue(app.acceptTranscript("Try the second opening."));  // A transcription retry.
      find(page, EditText.class, "Paste a post or web link").setText(
          "https://x.com/example/status/123?utm_source=share&lang=en");
      assertNull(mac.received);
      assertEquals(0, mac.pending());
      Button send = find(page, Button.class, "Send to Mac");
      assertEquals(View.VISIBLE, send.getVisibility());
      send.performClick();
      for (int i = 0; i < 250; i++) {
        shadowOf(android.os.Looper.getMainLooper()).idle();
        if (mac.received != null && mac.pending() == 0) break;
        Thread.sleep(10);
      }
      shadowOf(android.os.Looper.getMainLooper()).idle();
      assertNotNull(mac.received);
      assertEquals(0, mac.pending());
      assertEquals("https://x.com/example/status/123?lang=en", mac.received.getString("source"));
      assertEquals("Reference\nTry the second opening.", mac.received.getString("notes"));
      assertEquals(6, mac.received.length());
      assertFalse(send.isEnabled());
      find(page, EditText.class, "Speak or write a note").append(" One more angle.");
      assertTrue(send.isEnabled());
    } finally {
      mac.forget();
    }
  }
}
