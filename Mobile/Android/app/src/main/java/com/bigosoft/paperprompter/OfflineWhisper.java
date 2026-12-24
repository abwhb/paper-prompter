package com.bigosoft.paperprompter;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;

/** This same entry point runs in the installed app and in the host smoke test. */
final class OfflineWhisper {
  static final String MODEL = "ggml-base-q5_1.bin";

  private static native byte[] recognize(ByteBuffer model, short[] samples, String language);

  static String transcribe(ByteBuffer model, short[] samples, String language) throws IOException {
    if (!model.isDirect() || model.capacity() != 59_707_625)
      throw new IOException("Unexpected Whisper model");
    // Reject blank clips before inference. Silence can otherwise prompt invented text.
    int audible = 0;
    for (short value : samples)
      if (Math.abs((int) value) >= 64)
        ++audible;
    if (samples.length < VoiceFile.RATE / 4 || audible < VoiceFile.RATE / 50)
      return "";
    System.loadLibrary("voice_jni");
    byte[] result = recognize(model, samples, language);
    if (result == null)
      throw new IOException("No transcript");
    return new String(result, StandardCharsets.UTF_8).trim();
  }

  static String append(String existing, String transcript) {
    if (transcript.isEmpty() || existing.equals(transcript) || existing.endsWith("\n" + transcript))
      return existing;
    return existing + (existing.isEmpty() || existing.endsWith("\n") ? "" : "\n") + transcript;
  }
}
