package com.bigosoft.paperprompter;

import static org.junit.Assert.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** Uses real app files, queue, payload, receipts and AES. Substitute only hardware keys and LAN. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class OutboxTest {
  private static final String QR = "SP1|192.168.1.4|" + "ab".repeat(16) + "|" + "ac".repeat(32);
  private final Map<String,SecretKey> keys = new HashMap<>();
  private final List<String> ids = new ArrayList<>();
  private final class TestMac extends MacDelivery {
    boolean asleep, wrongAck;
    String moved;
    TestMac() { super(RuntimeEnvironment.getApplication()); }
    @Override SecretKey secret(String alias) { return keys.get(alias); }
    @Override void importKey(String alias, byte[] raw) { keys.put(alias, new SecretKeySpec(raw, "AES")); }
    @Override void deleteKey(String alias) { keys.remove(alias); }
    @Override String discover(String serviceID) { return moved; }
    @Override byte[] send(String host, SecretKey key, byte[] frame) throws Exception {
      JSONObject data = new JSONObject(new String(MacWire.open(key, frame, MacWire.SEND), StandardCharsets.UTF_8));
      ids.add(data.getString("id"));
      if (asleep || (moved != null && !moved.equals(host))) throw new IOException();
      return new JSONObject().put("version", 1).put("status", "saved")
          .put("id",wrongAck ? "wrong" : data.getString("id")).toString().getBytes(StandardCharsets.UTF_8);
    }
  }
  @Test public void persistsUntilMatchingReceiptEvenAfterRestart() throws Exception {
    TestMac mac = new TestMac();
    assertThrows(IOException.class, ()->mac.pair(QR.replace("192.168.1.4", "8.8.8.8")));
    mac.pair(QR);
    mac.enqueue("Title","https://example.org/test","keep this local","");
    File outbox = new File(RuntimeEnvironment.getApplication().getNoBackupFilesDir(),"mac-inbox-v1");
    File[] files = outbox.listFiles((f,n)->n.endsWith(".box"));
    assertEquals(1, files.length);
    byte[] persisted = Files.readAllBytes(files[0].toPath());
    assertFalse(new String(persisted, StandardCharsets.UTF_8).contains("keep this local"));
    mac.asleep = true;
    assertThrows(IOException.class, mac::deliver);
    TestMac restarted = new TestMac();
    assertEquals(1, restarted.pending());
    assertThrows(IOException.class, ()->restarted.pair(QR.replace("acac","aaaa")));
    restarted.wrongAck = true;
    assertThrows(IOException.class, restarted::deliver);
    assertArrayEquals(persisted, Files.readAllBytes(files[0].toPath()));
    restarted.wrongAck = false;
    restarted.moved = "192.168.1.7";
    restarted.deliver();
    assertEquals(restarted.moved, restarted.address());
    assertEquals(1, new HashSet<>(ids).size());
    assertEquals(0, restarted.pending());
    assertEquals("", restarted.deliver());
  }
  @Test public void rescanningSameMacKeepsQueueAndForgetRevokesIt() throws Exception {
    TestMac mac = new TestMac();
    mac.pair(QR);
    mac.enqueue("","","note number one","");
    mac.enqueue("","https://example.org","","");
    mac.pair(QR.replace("192.168.1.4","192.168.1.6"));
    assertEquals("192.168.1.6", mac.address());
    assertEquals(2, mac.pending());
    assertThrows(IOException.class, ()->mac.setAddress("not-local.example"));
    mac.forget();
    assertTrue(keys.isEmpty());
    assertFalse(mac.paired());
    mac.pair(QR);
    assertEquals(0, mac.pending());
    assertEquals("", mac.deliver());
  }
}
