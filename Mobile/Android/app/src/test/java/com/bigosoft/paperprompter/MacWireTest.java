package com.bigosoft.paperprompter;

import org.junit.Test;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.concurrent.*;

/** Portable JUnit checks using a real TCP loopback peer. */
public final class MacWireTest {
  private static final byte[] key = new byte[32];
  private static final byte[] json =
      "{\"notes\":\"A note • اردو • 🎬\",\"source\":\"https://example.org/video\"}"
          .getBytes(StandardCharsets.UTF_8);
  private static final byte[] ack =
      "{\"version\":1,\"status\":\"saved\"}".getBytes(StandardCharsets.UTF_8);
  private static int tests;

  private interface Check { void run() throws Exception; }

  private static void require(boolean condition, String why) {
    if (!condition) throw new AssertionError(why);
    tests++;
  }

  private static void reject(Check operation) throws Exception {
    try { operation.run(); }
    catch (IOException | IllegalArgumentException | java.security.GeneralSecurityException ok) {
      tests++;
      return;
    }
    throw new AssertionError("Unexpected acceptance");
  }

  // Fragment the receipt deliberately to exercise readFully and enforce bounded framing.
  private static void exchange(String mode) throws Exception {
    try (ServerSocket server = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
      server.setSoTimeout(3000);
      FutureTask<Void> peer = new FutureTask<>(() -> {
        try (Socket socket = server.accept()) {
          socket.setSoTimeout(3000);
          DataInputStream input = new DataInputStream(socket.getInputStream());
          int size = input.readInt();
          require(size == json.length + MacWire.OVERHEAD, "big-endian request framing");
          byte[] frame = new byte[size];
          input.readFully(frame);
          require(Arrays.equals(MacWire.open(key, frame, MacWire.SEND), json), "request body");
          DataOutputStream out = new DataOutputStream(socket.getOutputStream());
          byte[] reply = MacWire.seal(key, ack, MacWire.ACK);
          switch (mode) {
            case "oversize": out.writeInt(Integer.MAX_VALUE); break;
            case "negative": out.writeInt(-1); break;
            case "interrupted":
              out.writeInt(reply.length);
              out.write(reply, 0, 8);
              break;
            case "wrong-key":
              out.writeInt(reply.length);
              out.write(MacWire.seal(new byte[32], ack, MacWire.ACK));
              break;
            case "reflection":
              out.writeInt(frame.length);
              out.write(frame);
              break;
            default:
              out.writeInt(reply.length);
              out.write(reply, 0, 3);
              out.flush();
              out.write(reply, 3, reply.length - 3);
          }
        }
        return null;
      });
      new Thread(peer).start();
      Check send = () -> require(Arrays.equals(ack,
          MacWire.exchange("127.0.0.1", server.getLocalPort(), key, json)), "receipt");
      if ("saved".equals(mode)) send.run();
      else reject(send);
      peer.get(4, TimeUnit.SECONDS);
    }
  }

  @Test public void wireProtocol() throws Exception {
    tests = 0;
    new SecureRandom().nextBytes(key);
    for (String host : new String[]{"192.168.0.1","172.16.0.4","172.31.255.1","10.0.2.2","169.254.1.2"})
      require(MacWire.local(host).getHostAddress().equals(host), "private IP");
    for (String host : new String[]{"8.8.8.8","172.15.0.1","172.32.0.1","100.64.1.1","192.0.2.1",
        "127.0.0.1","0.0.0.0","localhost","my.mac.local","192.168.1.4:5000","10.0.1.256",
        "10.0.02.2","10.0.1.-1","10.0.0","::1","", "10.0.0.1 "})
      reject(() -> MacWire.local(host));
    require(MacWire.unhex("cd".repeat(32))[0] == (byte) 205, "hex");
    reject(() -> MacWire.unhex("01".repeat(31)));
    reject(() -> MacWire.unhex("zz".repeat(32)));
    byte[] frame = MacWire.seal(key, json, MacWire.SEND);
    require(!Arrays.equals(frame, MacWire.seal(key, json, MacWire.SEND)), "fresh IV");
    require(Arrays.equals(json, MacWire.open(key, frame, MacWire.SEND)), "round trip");
    reject(() -> MacWire.open(key, frame, MacWire.ACK));
    reject(() -> MacWire.open(key, new byte[27], MacWire.SEND));
    reject(() -> MacWire.open(new byte[32], frame, MacWire.SEND));
    for (int i : new int[]{0, 12, frame.length - 1}) {
      frame[i] ^= 1;
      reject(() -> MacWire.open(key, frame, MacWire.SEND));
      frame[i] ^= 1;
    }
    byte[] max = new byte[MacWire.MAX - MacWire.OVERHEAD];
    require(MacWire.seal(key, max, MacWire.SEND).length == MacWire.MAX, "max request");
    reject(() -> MacWire.seal(key, new byte[max.length + 1], MacWire.SEND));
    for (String mode : new String[]{"saved","oversize","negative","interrupted","wrong-key","reflection"})
      exchange(mode);
    System.out.println(tests + " MacWire checks passed.");
  }
}
