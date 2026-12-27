package com.bigosoft.paperprompter;

import com.google.zxing.*;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.io.*;
import java.net.*;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.awt.image.BufferedImage;
import javax.imageio.ImageIO;
import javax.crypto.spec.SecretKeySpec;

public final class PhonePeer {
  private static int port;
  private static byte[] key;

  private static void deliver(String id, String title, String source, String notes, String script) throws Exception {
    byte[] data = MacDelivery.message(id, title, source, notes, script);
    MacDelivery.checkReceipt(MacWire.exchange("127.0.0.1", port, key, data), id);
  }

  private static void reject(int length, byte[] frame) throws Exception {
    try (Socket s = new Socket("127.0.0.1", port)) {
      s.setSoTimeout(3000);
      DataOutputStream out = new DataOutputStream(s.getOutputStream());
      out.writeInt(length);
      out.write(frame);
      s.shutdownOutput();
      if (s.getInputStream().read() != -1) throw new AssertionError("Unexpected receipt");
    } catch (SocketException e) {
      if (!(e.getMessage().contains("reset") || e.getMessage().contains("Broken pipe"))) throw e;
    }
  }

  public static void main(String[] args) throws Exception {
    Process receiver = new ProcessBuilder(args[0], args[1]).redirectError(ProcessBuilder.Redirect.INHERIT).start();
    try {
      BufferedReader stdout = receiver.inputReader();
      port = Integer.parseInt(stdout.readLine());
      BufferedImage qr = ImageIO.read(new File(args[1], "code.png"));
      int w = qr.getWidth(), h = qr.getHeight();
      RGBLuminanceSource rgb = new RGBLuminanceSource(w, h, qr.getRGB(0, 0, w, h, null, 0, w));
      String[] pair = new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(rgb)))
          .getText().split("\\|");
      if (pair.length != 4 || !"SP1".equals(pair[0]) || !pair[2].matches("[0-9a-f]{32}"))
        throw new AssertionError("Bad pairing format");
      MacWire.local(pair[1]);
      key = MacWire.unhex(pair[3]);
      System.out.println("Decoded the Mac QR with the Android decoder.");
      String id = UUID.randomUUID().toString();
      byte[] data = MacDelivery.message(id, "Voice idea", "https://example.org/watch?a=2&b=3#clip",
          "Line one\nاردو 🎬", "# HOOK: Test");
      byte[] frame = MacWire.seal(key, data, MacWire.SEND);
      reject(Integer.MAX_VALUE, new byte[0]);
      reject(-1, new byte[0]);
      reject(frame.length, new byte[32]);
      reject(data.length, data);
      reject(frame.length, MacWire.seal(new byte[32], data, MacWire.SEND));
      reject(frame.length, MacWire.seal(key, data, MacWire.ACK));
      // First write completes, but the client loses the response. Resend the same queued bytes.
      try (Socket s = new Socket("127.0.0.1", port)) {
        s.setSoTimeout(3000);
        DataOutputStream out = new DataOutputStream(s.getOutputStream());
        out.writeInt(frame.length); out.write(frame); out.flush();
        if (s.getInputStream().read() < 0) throw new AssertionError("Missing response");
      }
      byte[] ack = MacWire.exchange(InetAddress.getByName("127.0.0.1"), port,
          new SecretKeySpec(key, "AES"), frame, null);
      MacDelivery.checkReceipt(ack, id);
      byte[] conflict = MacWire.seal(key, MacDelivery.message(id, "", "", "changed", ""), MacWire.SEND);
      reject(conflict.length, conflict);
      deliver(UUID.randomUUID().toString(), "", "https://example.org/research", "", "");
      deliver(UUID.randomUUID().toString(), "", "", "a note by itself", "");
      System.out.println("Receipts, retry after dropped ACK and 7 rejected inputs passed.");
      receiver.getOutputStream().write("finish\n".getBytes(java.nio.charset.StandardCharsets.US_ASCII));
      receiver.getOutputStream().close();
      if (!receiver.waitFor(8, TimeUnit.SECONDS) || receiver.exitValue() != 0)
        throw new AssertionError("Receiver verification failed");
      System.out.println(stdout.readLine());
    } finally { if (receiver.isAlive()) receiver.destroyForcibly(); }
  }
}
