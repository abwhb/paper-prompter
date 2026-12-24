package com.bigosoft.paperprompter;

import android.app.Application;

/** Keep an in-flight transcription alive across editor and configuration changes. */
public final class NotebookApp extends Application {
  VoiceNotes voices;

  @Override
  public void onCreate() {
    super.onCreate();
    voices = new VoiceNotes(this);
  }
}
