package com.bigosoft.paperprompter;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.Arrays;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.*;

/** Android and desktop-JVM compatible transport for the Mac inbox. */
final class MacWire {
  static final String SEND = "someplace-send-v1", ACK = "someplace-ack-v1";
  static final int PORT = 48571, MAX = 1 << 20, OVERHEAD = 12 + 16;
  private static final ScheduledExecutorService DEADLINES =
      Executors.newSingleThreadScheduledExecutor(r -> {
        Thread t = new Thread(r, "Someplace deadline");
        t.setDaemon(true);
        return t;
      });

  static byte[] unhex(String value) {
    if (!value.matches("[0-9a-f]{64}")) throw new IllegalArgumentException("Invalid pairing key.");
    byte[] bytes = new byte[32];
    for (int i = 0; i < bytes.length; i++)
      bytes[i] = (byte) Integer.parseInt(value.substring(i * 2, i * 2 + 2), 16);
    return bytes;
  }

  /** Parse canonical dotted decimal only. Never perform a DNS lookup for a scanned address. */
  static InetAddress local(String host) throws IOException {
    if (!host.matches("(?:[0-9]{1,3}\\.){3}[0-9]{1,3}"))
      throw new IOException("Enter the Mac’s local IPv4 address.");
    String[] octets = host.split("\\.");
    byte[] bytes = new byte[4];
    for (int i = 0; i < bytes.length; i++) bytes[i] = (byte) Integer.parseInt(octets[i]);
    InetAddress ip = InetAddress.getByAddress(bytes);
    if (!ip.getHostAddress().equals(host) || !(ip.isSiteLocalAddress() || ip.isLinkLocalAddress()))
      throw new IOException("Use a private Wi-Fi address shown by Paper Prompter.");
    return ip;
  }

  static byte[] seal(byte[] key, byte[] plain, String aad) throws GeneralSecurityException {
    return seal(new SecretKeySpec(key, "AES"), plain, aad);
  }

  static byte[] seal(SecretKey key, byte[] plain, String aad) throws GeneralSecurityException {
    if (plain.length > MAX - OVERHEAD) throw new GeneralSecurityException("Idea too large.");
    Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
    // Keystore generates a fresh IV for each encryption and never exports the AES key.
    cipher.init(Cipher.ENCRYPT_MODE, key);
    cipher.updateAAD(aad.getBytes(StandardCharsets.UTF_8));
    byte[] nonce = cipher.getIV();
    if (nonce.length != 12) throw new GeneralSecurityException("Unsupported IV length.");
    byte[] result = Arrays.copyOf(nonce, plain.length + OVERHEAD);
    int size = cipher.doFinal(plain, 0, plain.length, result, nonce.length);
    if (size != plain.length + 16) throw new GeneralSecurityException("Unsupported tag length.");
    return result;
  }

  static byte[] open(byte[] key, byte[] sealed, String aad) throws GeneralSecurityException {
    return open(new SecretKeySpec(key, "AES"), sealed, aad);
  }

  static byte[] open(SecretKey key, byte[] sealed, String aad) throws GeneralSecurityException {
    if (sealed.length < OVERHEAD || sealed.length > MAX)
      throw new GeneralSecurityException("Invalid frame size.");
    Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
    cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, sealed, 0, 12));
    cipher.updateAAD(aad.getBytes(StandardCharsets.UTF_8));
    return cipher.doFinal(sealed, 12, sealed.length - 12);
  }

  static byte[] exchange(String host, byte[] key, byte[] json) throws Exception {
    return exchange(local(host), PORT, new SecretKeySpec(key, "AES"), seal(key, json, SEND), null);
  }

  // Interoperability harness only. The app always uses local() and the fixed port.
  static byte[] exchange(String host, int port, byte[] key, byte[] json) throws Exception {
    InetAddress ip = "127.0.0.1".equals(host) ? InetAddress.getByAddress(new byte[]{127, 0, 0, 1})
                                            : local(host);
    return exchange(ip, port, new SecretKeySpec(key, "AES"), seal(key, json, SEND), null);
  }

  interface Bind { void toNetwork(Socket socket) throws IOException; }

  static byte[] exchange(InetAddress ip, int port, SecretKey key, byte[] frame, Bind bind)
      throws Exception {
    if (frame.length < OVERHEAD || frame.length > MAX) throw new IOException("Invalid frame size.");
    try (Socket socket = new Socket(Proxy.NO_PROXY)) {
      // SO_TIMEOUT alone cannot bound a blocked write to a peer that stopped reading.
      ScheduledFuture<?> deadline = DEADLINES.schedule(() -> {
        try { socket.close(); } catch (IOException ignored) {}
      }, 10, TimeUnit.SECONDS);
      try {
        if (bind != null) bind.toNetwork(socket);
        socket.connect(new InetSocketAddress(ip, port), 2500);
        socket.setSoTimeout(4500);
        DataOutputStream out = new DataOutputStream(socket.getOutputStream());
        out.writeInt(frame.length);
        out.write(frame);
        out.flush();
        DataInputStream in = new DataInputStream(socket.getInputStream());
        int size = in.readInt();
        if (size < OVERHEAD || size > 4096) throw new IOException("Invalid receipt size.");
        byte[] ack = new byte[size];
        in.readFully(ack);
        return open(key, ack, ACK);
      } finally {
        deadline.cancel(false);
      }
    }
  }
}
