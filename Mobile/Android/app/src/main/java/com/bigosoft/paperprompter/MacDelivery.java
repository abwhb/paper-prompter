package com.bigosoft.paperprompter;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.RouteInfo;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Handler;
import android.os.Looper;
import android.util.AtomicFile;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.function.Consumer;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import android.security.keystore.KeyProperties;
import android.security.keystore.KeyProtection;
import org.json.JSONObject;

/** One paired Mac. Every delivery keeps its UUID and ciphertext through process death and retries. */
class MacDelivery {
  private static final Object LOCK = new Object();
  private static final ExecutorService WORK = Executors.newSingleThreadExecutor();
  // Activity, share sheet and retry job may all request the same delivery at once.
  private static final Batch BATCH = new Batch();
  private final Context context;
  private final File root;
  private final AtomicFile profile;

  MacDelivery(Context context) {
    this.context = context.getApplicationContext();
    root = new File(this.context.getNoBackupFilesDir(), "mac-inbox-v1");
    profile = new AtomicFile(new File(root, "destination"));
  }

  private static final class Mac {
    final String id, host, alias;
    Mac(String id, String host, String alias) {
      this.id = id;
      this.host = host;
      this.alias = alias;
    }
  }

  private static KeyStore store() throws GeneralSecurityException, IOException {
    KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
    ks.load(null);
    return ks;
  }

  // Isolate AndroidKeyStore access from the durable outbox and its retry policy.
  void importKey(String alias, byte[] raw) throws Exception {
    KeyProtection policy = new KeyProtection.Builder(
        KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build();
    store().setEntry(alias, new KeyStore.SecretKeyEntry(new SecretKeySpec(raw, "AES")), policy);
  }

  void deleteKey(String alias) throws GeneralSecurityException, IOException {
    store().deleteEntry(alias);
  }

  SecretKey secret(String alias) throws Exception {
    SecretKey key = (SecretKey) store().getKey(alias, null);
    if (key == null) throw new InvalidKeyException();
    return key;
  }

  private static void write(AtomicFile file, byte[] bytes) throws IOException {
    FileOutputStream out = file.startWrite();
    try {
      out.write(bytes);
      out.getFD().sync();
      file.finishWrite(out);
    } catch (IOException | RuntimeException e) {
      file.failWrite(out);
      throw e;
    }
    // AtomicFile can also report a failed rename only in the system log.
    if (!Arrays.equals(file.readFully(), bytes)) throw new IOException("Couldn’t save to this phone.");
  }

  private Mac current() {
    try {
      String[] p = new String(profile.readFully(), StandardCharsets.UTF_8).split("\\|", -1);
      if (p.length != 3 || !p[0].matches("[0-9a-f]{32}") || !p[2].matches("sp-[0-9a-f-]{36}"))
        return null;
      MacWire.local(p[1]);
      return new Mac(p[0], p[1], p[2]);
    } catch (IOException e) {
      return null;
    }
  }

  private void persist(Mac mac) throws IOException {
    write(profile, (mac.id + "|" + mac.host + "|" + mac.alias).getBytes(StandardCharsets.UTF_8));
  }

  private boolean same(Mac mac) {
    Mac live = current();
    return live != null && live.alias.equals(mac.alias);
  }

  boolean paired() {
    synchronized (LOCK) { return current() != null; }
  }

  String address() {
    synchronized (LOCK) {
      Mac mac = current();
      return mac == null ? "" : mac.host;
    }
  }

  String pair(String pairingText) throws Exception {
    String[] p = pairingText.trim().split("\\|", -1);
    if (p.length != 4 || !"SP1".equals(p[0]) || !p[2].matches("[0-9a-f]{32}"))
      throw new IOException("Scan the pairing code in Paper Prompter.");
    MacWire.local(p[1]);
    byte[] raw = MacWire.unhex(p[3]);
    try {
      synchronized (LOCK) {
        Mac old = current();
        Mac next = new Mac(p[2], p[1], "sp-" + UUID.randomUUID());
        if (old != null && pending() > 0) {
          // A fresh scan of the same QR (e.g. after DHCP) can refresh the address safely.
          byte[] proof = MacWire.seal(raw, new byte[]{1}, "someplace-pair-check-v1");
          try {
            if (!old.id.equals(next.id)) throw new InvalidKeyException();
            MacWire.open(secret(old.alias), proof, "someplace-pair-check-v1");
          } catch (GeneralSecurityException e) {
            throw new IOException("Send queued ideas first, or forget the previous Mac.");
          }
          setAddress(next.host);
          return next.host;
        }
        importKey(next.alias, raw);
        try { persist(next); }
        catch (IOException e) { deleteKey(next.alias); throw e; }
        if (old != null) discard(old);
        BATCH.changed();
        return next.host;
      }
    } finally {
      Arrays.fill(raw, (byte) 0);
    }
  }

  void setAddress(String host) throws Exception {
    synchronized (LOCK) {
      Mac mac = current();
      if (mac == null) throw new IOException("Pair your Mac first.");
      MacWire.local(host.trim());
      persist(new Mac(mac.id, host.trim(), mac.alias));
      BATCH.changed();
    }
  }

  private File[] files(Mac mac) {
    File[] files = root.listFiles((d, name) -> name.startsWith(mac.alias + "_") && name.endsWith(".box"));
    if (files == null) return new File[0];
    Arrays.sort(files, Comparator.comparing(File::getName));
    return files;
  }

  int pending() {
    synchronized (LOCK) {
      Mac mac = current();
      return mac == null ? 0 : files(mac).length;
    }
  }

  private void discard(Mac mac) {
    try { deleteKey(mac.alias); } catch (GeneralSecurityException | IOException ignored) {}
    for (File file : files(mac)) new AtomicFile(file).delete();
  }

  void forget() {
    synchronized (LOCK) {
      Mac mac = current();
      profile.delete();
      if (mac != null) discard(mac);
      BATCH.changed();
    }
  }

  private static boolean space(int c) {
    // Include non-breaking spaces and Foundation's extra whitespace characters.
    return Character.isWhitespace(c) || Character.isSpaceChar(c) || c == 0x85 || c == 0x200b;
  }

  static byte[] message(String id, String title, String source, String notes, String script)
      throws Exception {
    for (String text : new String[]{title, source, notes, script}) {
      if (text.indexOf(0) >= 0 || !StandardCharsets.UTF_8.newEncoder().canEncode(text))
        throw new IOException("Remove invalid characters and try again.");
    }
    source = source.trim();
    if (source.isEmpty() && notes.chars().allMatch(MacDelivery::space)
        && script.chars().allMatch(MacDelivery::space))
      throw new IOException("Add a link, note or script first.");
    if (!source.isEmpty()) {
      try {
        URI url = new URI(source);
        if (!("http".equalsIgnoreCase(url.getScheme()) || "https".equalsIgnoreCase(url.getScheme()))
            || url.getHost() == null || url.getHost().isEmpty() || url.getRawUserInfo() != null
            || source.chars().anyMatch(MacDelivery::space))
          throw new IOException("Use a complete web link without credentials.");
      } catch (URISyntaxException e) {
        throw new IOException("Use a complete http or https link.");
      }
    }
    if (bytes(title) > 2048 || bytes(source) > 8192 || bytes(notes) > 524288 || bytes(script) > 524288)
      throw new IOException("Shorten the title, link or text and try again.");
    byte[] data = new JSONObject().put("version", 1).put("id", id).put("title", title)
        .put("source", source).put("notes", notes).put("script", script)
        .toString().getBytes(StandardCharsets.UTF_8);
    if (data.length > MacWire.MAX - MacWire.OVERHEAD) throw new IOException("This idea is over 1 MB.");
    return data;
  }

  void enqueue(String title, String source, String notes, String script) throws Exception {
    String id = UUID.randomUUID().toString();
    byte[] data = message(id, title, source, notes, script);
    synchronized (LOCK) {
      Mac mac = current();
      if (mac == null) throw new IOException("Pair your Mac first.");
      if (files(mac).length >= 100) throw new IOException("Send queued ideas before adding more.");
      File out = new File(root, mac.alias + "_" + System.currentTimeMillis() + "_" + id + ".box");
      write(new AtomicFile(out), MacWire.seal(secret(mac.alias), data, MacWire.SEND));
      BATCH.changed();
    }
  }

  private static int bytes(String s) { return s.getBytes(StandardCharsets.UTF_8).length; }

  /** Access under LOCK. A new item arriving during I/O gets its own pass. */
  static final class Batch {
    private List<Consumer<String>> callbacks = new ArrayList<>();
    private boolean changed;

    boolean join(Consumer<String> callback) {
      callbacks.add(callback);
      return callbacks.size() == 1;
    }

    void start() { changed = false; }
    void changed() { changed = true; }

    List<Consumer<String>> finish() {
      if (changed) return null;
      List<Consumer<String>> completed = callbacks;
      callbacks = new ArrayList<>();
      return completed;
    }
  }

  /** Never hold LOCK during network traffic or discovery. Serialize across activities and jobs. */
  void flush(Consumer<String> onStatus) {
    synchronized (LOCK) {
      if (!BATCH.join(onStatus)) return;
    }
    WORK.execute(() -> {
      while (true) {
        synchronized (LOCK) { BATCH.start(); }
        String status;
        try { status = deliver(); }
        catch (Exception e) {
          status = pending() > 0
              ? "Still queued. Open Paper Prompter on the same Wi-Fi and retry."
              : "";
        }
        List<Consumer<String>> completed;
        synchronized (LOCK) { completed = BATCH.finish(); }
        if (completed == null) continue;
        String result = status;
        Handler ui = new Handler(Looper.getMainLooper());
        for (Consumer<String> callback : completed) ui.post(() -> callback.accept(result));
        return;
      }
    });
  }

  static void checkReceipt(byte[] reply, String id) throws Exception {
    JSONObject ack = new JSONObject(new String(reply, StandardCharsets.UTF_8));
    if (!Integer.valueOf(1).equals(ack.opt("version")) || !"saved".equals(ack.opt("status"))
        || !id.equalsIgnoreCase(ack.getString("id")))
      throw new IOException("Unconfirmed delivery.");
  }

  // A private address can also exist on a carrier network. Bind this one socket to
  // a directly connected Wi-Fi or Ethernet LAN, with no gateway or mobile fallback.
  @SuppressWarnings("deprecation")
  byte[] send(String host, SecretKey key, byte[] frame) throws Exception {
    InetAddress ip = MacWire.local(host);
    ConnectivityManager cm = context.getSystemService(ConnectivityManager.class);
    for (Network network : cm.getAllNetworks()) {
      NetworkCapabilities caps = cm.getNetworkCapabilities(network);
      if (caps == null || !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
          || !(caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
               || caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))) continue;
      LinkProperties link = cm.getLinkProperties(network);
      if (link == null) continue;
      for (RouteInfo route : link.getRoutes()) {
        if (!route.isDefaultRoute() && !route.hasGateway() && route.matches(ip))
          return MacWire.exchange(ip, MacWire.PORT, key, frame, network::bindSocket);
      }
    }
    throw new IOException("Join your Mac’s Wi-Fi.");
  }

  String deliver() throws Exception {
    Mac mac;
    File[] messages;
    synchronized (LOCK) {
      mac = current();
      if (mac == null || (messages = files(mac)).length == 0) return "";
    }
    SecretKey key = secret(mac.alias);
    String host = mac.host;
    boolean searched = false;
    int sent = 0;
    for (File message : messages) {
      String filename = message.getName();
      String id = filename.substring(filename.lastIndexOf('_') + 1, filename.length() - 4);
      AtomicFile entry = new AtomicFile(message);
      byte[] frame;
      synchronized (LOCK) {
        if (!same(mac)) return "";
        frame = entry.readFully();
      }
      byte[] reply;
      try {
        reply = send(host, key, frame);
      } catch (IOException | GeneralSecurityException e) {
        if (searched) throw e;
        searched = true;
        host = discover(mac.id);
        if (host == null) throw e;
        synchronized (LOCK) { if (!same(mac)) return ""; }
        reply = send(host, key, frame);
      }
      checkReceipt(reply, id);
      synchronized (LOCK) {
        if (!same(mac)) return "";
        entry.delete();
        if (message.exists()) throw new IOException("Unable to update outbox.");
        if (!host.equals(mac.host) && current().host.equals(mac.host))
          persist(new Mac(mac.id, host, mac.alias));
      }
      sent++;
    }
    return sent == 1 ? "Saved in your Mac inbox." : sent + " ideas saved in your Mac inbox.";
  }

  // Use APIs shared by Android 12 and newer. Only a matching authenticated receipt updates the host.
  @SuppressWarnings("deprecation")
  String discover(String serviceID) throws InterruptedException {
    NsdManager nsd = context.getSystemService(NsdManager.class);
    if (nsd == null) return null;
    String name = "Someplace-" + serviceID.substring(0, 12);
    CountDownLatch done = new CountDownLatch(1);
    class Search implements NsdManager.DiscoveryListener, NsdManager.ResolveListener {
      volatile String host;
      public void onDiscoveryStarted(String type) {}
      public void onDiscoveryStopped(String type) {}
      public void onServiceLost(NsdServiceInfo service) {}
      public void onStartDiscoveryFailed(String type, int code) { done.countDown(); }
      public void onStopDiscoveryFailed(String type, int code) { done.countDown(); }
      public void onResolveFailed(NsdServiceInfo service, int code) { done.countDown(); }
      public void onServiceFound(NsdServiceInfo service) {
        if (!name.equalsIgnoreCase(service.getServiceName()) || done.getCount() == 0) return;
        try { nsd.resolveService(service, this); }
        catch (RuntimeException e) { done.countDown(); }
      }
      public void onServiceResolved(NsdServiceInfo service) {
        if (service.getPort() == MacWire.PORT) {
          List<InetAddress> addresses = android.os.Build.VERSION.SDK_INT >= 34
              ? service.getHostAddresses() : Collections.singletonList(service.getHost());
          for (InetAddress ip : addresses) {
            if (ip instanceof Inet4Address && (ip.isSiteLocalAddress() || ip.isLinkLocalAddress())) {
              host = ip.getHostAddress();
              break;
            }
          }
        }
        done.countDown();
      }
    }
    Search search = new Search();
    nsd.discoverServices("_someplace._tcp.", NsdManager.PROTOCOL_DNS_SD, search);
    try {
      done.await(4500, TimeUnit.MILLISECONDS);
      return search.host;
    } finally {
      done.countDown();
      try { nsd.stopServiceDiscovery(search); } catch (RuntimeException ignored) {}
    }
  }
}
