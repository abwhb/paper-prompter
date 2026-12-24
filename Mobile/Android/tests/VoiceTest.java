package com.bigosoft.paperprompter;

import java.io.*;
import java.nio.*;
import java.nio.channels.FileChannel;
import java.nio.file.*;
import java.util.*;

/** Exercises capture boundaries and the real JNI path without a microphone or Android services. */
public class VoiceTest {
  public static void main(String[] args) throws Exception {
    File root = Files.createTempDirectory("voice-test-").toFile();
    UUID a = UUID.randomUUID(), b = UUID.randomUUID();
    try {
      try {
        VoiceFile.record(root, a, (buf, len) -> -1);
        throw new AssertionError("Empty clip accepted");
      } catch (IOException expected) {}
      assert VoiceFile.list(root, a).length == 0;
      File max = VoiceFile.record(root, b, (buf, len) -> len);
      assert VoiceFile.read(max).length == VoiceFile.RATE * 180;
      byte[] pcm = Files.readAllBytes(Path.of(args[0]));
      ByteArrayInputStream audio = new ByteArrayInputStream(pcm);
      File clip = VoiceFile.record(root, a, (buf, len) -> audio.read(buf, 0, len));
      short[] samples = VoiceFile.read(clip);
      assert samples.length * 2 == pcm.length;
      assert VoiceFile.list(root, a).length == 1;
      try (FileChannel file = FileChannel.open(Path.of(args[1]))) {
        ByteBuffer model = file.map(FileChannel.MapMode.READ_ONLY, 0, file.size());
        assert OfflineWhisper.transcribe(model, VoiceFile.read(max), "auto").isEmpty();
        for (String lang : new String[] {"auto", "en"}) {
          String spoken = OfflineWhisper.transcribe(model, samples, lang);
          System.out.println(lang + " → " + spoken);
          String lower = spoken.toLowerCase(Locale.ROOT);
          assert lower.contains("fellow") && lower.contains("country");
          String edited = OfflineWhisper.append("My angle", spoken);
          assert edited.equals("My angle\n" + spoken);
          assert OfflineWhisper.append(edited, spoken).equals(edited);
        }
      }
      try (RandomAccessFile damaged = new RandomAccessFile(clip, "rw")) {
        damaged.setLength(damaged.length() - 2);
      }
      try {
        VoiceFile.read(clip);
        throw new AssertionError("Truncated WAV accepted");
      } catch (IOException expected) {}
      assert VoiceFile.removeAll(root, a);
      assert !clip.exists() && max.exists();
      System.out.println("Voice storage, cap, silence, JNI, retry and isolation checks passed.");
    } finally {
      VoiceFile.removeAll(root, a);
      VoiceFile.removeAll(root, b);
      new File(root, "voice").delete();
      root.delete();
    }
  }
}
