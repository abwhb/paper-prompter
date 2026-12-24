package com.bigosoft.paperprompter;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.AssetFileDescriptor;
import android.media.*;
import android.os.*;
import android.util.AtomicFile;
import java.io.*;
import java.lang.ref.WeakReference;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import org.json.*;

/** One local recording or transcription at a time, independent of editor navigation. */
final class VoiceNotes {
  enum Stage { IDLE, RECORDING, SAVING, TRANSCRIBING }

  private final Context app;
  private final Handler main = new Handler(Looper.getMainLooper());
  private WeakReference<Notebook> screen = new WeakReference<>(null);
  private volatile boolean stop;
  private volatile int samples;
  private ByteBuffer model;
  private Stage stage = Stage.IDLE;
  private UUID owner;
  private String status = "";

  VoiceNotes(Context app) {
    this.app = app;
  }

  void observe(Notebook activity) {
    screen = new WeakReference<>(activity);
  }

  void detach(Notebook activity) {
    if (screen.get() == activity)
      screen.clear();
  }

  boolean busy() {
    return stage != Stage.IDLE;
  }

  boolean owns(UUID note) {
    return note.equals(owner);
  }

  boolean recording(UUID note) {
    return owns(note) && stage == Stage.RECORDING;
  }

  int seconds() {
    return samples / VoiceFile.RATE;
  }

  String description(UUID note) {
    if (owns(note) && !status.isEmpty())
      return status;
    return busy() ? "Working on another voice note…"
                  : "Up to 3 minutes. Whisper transcribes on this device after you stop.";
  }

  private void update(Stage next, String message) {
    stage = next;
    status = message;
    Notebook view = screen.get();
    if (view != null)
      view.refreshVoice();
  }

  void stopCapture() {
    if (stage == Stage.RECORDING) {
      stop = true;
      update(Stage.SAVING, "Saving your recording…");
    }
  }

  void start(UUID note, File existing, String language) {
    if (busy())
      return;
    owner = note;
    samples = 0;
    stop = false;
    if (existing == null)
      update(Stage.RECORDING, "Recording on this phone…");
    else
      update(Stage.TRANSCRIBING, "Transcribing with Whisper…");
    new Thread(() -> {
      File clip = existing;
      if (clip == null) {
        try {
          clip = capture(note);
          main.post(() -> update(Stage.TRANSCRIBING, "Audio saved. Transcribing with Whisper…"));
        } catch (IOException | RuntimeException ex) {
          main.post(() -> update(Stage.IDLE, "Recording failed. Check your microphone and free space."));
          return;
        }
      }
      try {
        String transcript = OfflineWhisper.transcribe(model(), VoiceFile.read(clip), language);
        main.post(() -> complete(note, transcript));
      } catch (IOException | RuntimeException | LinkageError | OutOfMemoryError ex) {
        main.post(() -> update(Stage.IDLE, "Audio saved. Tap Transcribe to retry."));
      }
    }, "offline-voice").start();
  }

  // Use the editor's current text when possible. Otherwise, merge into the saved note on the
  // same main thread as manual saves. Never append to whichever note happens to be in front.
  private void complete(UUID note, String transcript) {
    if (transcript.isEmpty()) {
      update(Stage.IDLE, "Audio saved. No clear speech detected. Choose a language and retry.");
      return;
    }
    Notebook view = screen.get();
    try {
      if (view != null && view.editing(note)) {
        if (!view.acceptTranscript(transcript))
          throw new IOException();
      } else {
        File file = new File(app.getFilesDir(), note + ".json");
        JSONObject idea = new JSONObject(
            new String(new AtomicFile(file).readFully(), StandardCharsets.UTF_8));
        idea.put("notes", OfflineWhisper.append(idea.getString("notes"), transcript));
        idea.put("modified", System.currentTimeMillis() / 1000.0);
        Notebook.write(file, idea);
      }
      update(Stage.IDLE, "Transcript saved. Edit the text above.");
    } catch (IOException | JSONException ex) {
      update(Stage.IDLE, "Audio saved. Shorten the note or free some space, then tap Transcribe.");
    }
  }

  // Use the uncompressed asset directly from the APK. The raw file descriptor starts at
  // the beginning of the ZIP, so respect the asset's byte offset when mapping the model.
  private ByteBuffer model() throws IOException {
    if (model == null) {
      try (AssetFileDescriptor asset = app.getAssets().openFd(OfflineWhisper.MODEL);
           FileInputStream stream = new ParcelFileDescriptor.AutoCloseInputStream(
               ParcelFileDescriptor.dup(asset.getFileDescriptor()))) {
        model = stream.getChannel().map(
            FileChannel.MapMode.READ_ONLY, asset.getStartOffset(), asset.getLength());
      }
    }
    return model;
  }

  private File capture(UUID note) throws IOException {
    if (app.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED)
      throw new IOException();
    final int channel = AudioFormat.CHANNEL_IN_MONO;
    final int format = AudioFormat.ENCODING_PCM_16BIT;
    int min = AudioRecord.getMinBufferSize(VoiceFile.RATE, channel, format);
    if (min <= 0 || stop)
      throw new IOException();
    AudioRecord recorder = new AudioRecord.Builder()
        .setAudioSource(MediaRecorder.AudioSource.MIC)
        .setAudioFormat(new AudioFormat.Builder()
                            .setSampleRate(VoiceFile.RATE)
                            .setChannelMask(channel)
                            .setEncoding(format)
                            .build())
        .setBufferSizeInBytes(Math.max(8192, min * 2))
        .build();
    try {
      if (stop || recorder.getState() != AudioRecord.STATE_INITIALIZED)
        throw new IOException();
      recorder.startRecording();
      if (recorder.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
        throw new IOException();
      return VoiceFile.record(app.getFilesDir(), note, (buffer, room) -> {
        // A disconnected mic must not strand the worker in a blocking read. Keep the audio
        // already received when Android reports a dead input or no more samples arrive.
        long deadline = SystemClock.elapsedRealtime() + 3000;
        while (!stop && SystemClock.elapsedRealtime() < deadline) {
          int count = recorder.read(buffer, 0, room, AudioRecord.READ_NON_BLOCKING);
          if (count < 0)
            return -1;
          if (count > 0) {
            samples += count / 2;
            return count;
          }
          SystemClock.sleep(12);
        }
        return -1;
      });
    } finally {
      recorder.release();
    }
  }
}
