package com.bigosoft.paperprompter;
import java.io.*;
import java.nio.charset.StandardCharsets;
import org.json.*;

public class TransferTest {
  private static JSONObject decode(JSONObject share) throws Exception {
    byte[] bytes = share.toString().getBytes(StandardCharsets.UTF_8);
    return Notebook.decode(new ByteArrayInputStream(bytes));
  }
  public static void main(String[] args) throws Exception {
    JSONObject initial = new JSONObject()
        .put("version", 1)
        .put("title", "How to frame the shot")
        .put("source", "")
        .put("notes", "Study the cut.")
        .put("script", "")
        .put("shots", new JSONArray())
        .put("voice", new JSONArray().put("sample.m4a"))
        .put("sharedText", true);
    JSONObject first = decode(initial);
    JSONObject second = decode(first);
    assert Boolean.TRUE.equals(second.get("sharedText"));
    assert !first.getString("id").equals(second.getString("id"));
    assert second.getJSONArray("voice").length() == 0;
    assert second.getString("notes").equals("Study the cut.");
    assert Research.sourceName(second.getString("source"), false, second.optBoolean("sharedText")).equals("Text");
    initial.remove("sharedText");
    assert !decode(initial).has("sharedText");
    assert !decode(initial.put("sharedText", false)).has("sharedText");
    assert !decode(initial.put("sharedText", "true")).has("sharedText");
    System.out.println("Passed draft round trip, excerpt marker, caption and media isolation.");
  }
}
