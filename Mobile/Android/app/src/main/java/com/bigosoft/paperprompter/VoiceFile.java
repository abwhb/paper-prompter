package com.bigosoft.paperprompter;

import java.io.*;
import java.nio.*;
import java.util.*;

/** Only reads the fixed-format mono PCM16 files this recorder creates. */
final class VoiceFile {
  static final int RATE = 16_000;
  static final int MAX_SECONDS = 180;
  static final int MAX_BYTES = RATE * 2 * MAX_SECONDS;
  private static final int HEADER = 44;

  static File folder(File root, UUID id) {
    // Imported drafts have fresh IDs. Never use filenames from the share intent or JSON.
    return new File(new File(root, "voice"), id.toString());
  }

  static File[] list(File root, UUID id) {
    File[] clips = folder(root, id).listFiles((d, name) -> name.endsWith(".wav"));
    if (clips == null)
      return new File[0];
    Arrays.sort(clips, Comparator.comparingLong(File::lastModified).reversed());
    return clips;
  }

  static boolean removeAll(File root, UUID id) {
    File dir = folder(root, id);
    if (!dir.exists())
      return true;
    File[] clips = dir.listFiles();
    if (clips == null)
      return false;
    for (File clip : clips)
      if (!clip.delete())
        return false;
    return dir.delete();
  }

  private static byte[] header(int size) {
    return ByteBuffer.allocate(HEADER).order(ByteOrder.LITTLE_ENDIAN)
        .putInt(0x46464952).putInt(size + 36) // RIFF
        .putInt(0x45564157).putInt(0x20746d66).putInt(16) // WAVE fmt
        .putShort((short) 1).putShort((short) 1).putInt(RATE).putInt(RATE * 2)
        .putShort((short) 2).putShort((short) 16)
        .putInt(0x61746164).putInt(size).array(); // data
  }

  interface Input {
    int read(byte[] buffer, int limit) throws IOException;
  }

  static File record(File root, UUID id, Input input) throws IOException {
    File dir = folder(root, id);
    if (!dir.isDirectory() && !dir.mkdirs())
      throw new IOException("Could not create recording folder");
    File temp = File.createTempFile("voice-", ".partial", dir);
    File target = new File(dir, UUID.randomUUID() + ".wav");
    try {
      try (RandomAccessFile out = new RandomAccessFile(temp, "rw")) {
        out.seek(HEADER);
        byte[] buffer = new byte[4096];
        int size = 0;
        while (size < MAX_BYTES) {
          int room = Math.min(buffer.length, MAX_BYTES - size);
          int n = input.read(buffer, room);
          if (n <= 0)
            break;
          if (n > room || n % 2 != 0)
            throw new IOException("Invalid PCM sample count");
          out.write(buffer, 0, n);
          size += n;
        }
        if (size == 0)
          throw new IOException("No audio captured");
        out.seek(0);
        out.write(header(size));
        out.getFD().sync();
      }
      if (!temp.renameTo(target))
        throw new IOException("Could not save audio");
      return target;
    } finally {
      if (temp.exists())
        temp.delete();
    }
  }

  static short[] read(File file) throws IOException {
    long size = file.length() - HEADER;
    if (size <= 0 || size > MAX_BYTES || size % 2 != 0)
      throw new IOException("Invalid audio length");
    try (DataInputStream input = new DataInputStream(new FileInputStream(file))) {
      byte[] h = new byte[HEADER];
      input.readFully(h);
      if (!Arrays.equals(h, header((int) size)))
        throw new IOException("Unexpected audio format");
      byte[] raw = new byte[(int) size];
      input.readFully(raw);
      short[] result = new short[(int) size / 2];
      ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(result);
      return result;
    }
  }
}
