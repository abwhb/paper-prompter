package com.bigosoft.paperprompter;

public final class ResearchTest {
  private static int checks;
  private static void check(String actual, String expected) {
    checks++;
    if (!actual.equals(expected))
      throw new AssertionError("expected " + expected + " but got " + actual);
  }

  public static void main(String[] args) {
    String[][] labels = {
        {"X", "x.com", "mobile.twitter.com", "t.co"},
        {"TikTok", "vm.tiktok.com", "vt.tiktok.com", "www.tiktok.com"},
        {"Instagram", "instagram.com", "www.instagram.com"},
        {"Threads", "www.threads.net", "threads.com"},
        {"YouTube", "m.youtube.com", "youtu.be"},
        {"Reddit", "reddit.com", "redd.it"},
        {"LinkedIn", "linkedin.com", "lnkd.in"},
        {"Facebook", "facebook.com", "fb.watch"},
        {"Pinterest", "pinterest.com", "pin.it"},
        {"Bluesky", "bsky.app"},
        {"example.org", "example.org"},
        {"x.com.example.org", "x.com.example.org"},
        {"notiktok.com", "notiktok.com"}};
    for (String[] group : labels)
      for (int i = 1; i < group.length; ++i)
        check(Research.label("https://" + group[i] + "/post"), group[0]);

    String x = "https://x.com/alex/status/123";
    Research post = Research.parse("How the shot opens.\n" + x + "?s=46&t=secret", "Framing", null);
    check(post.notes, "How the shot opens.");
    check(post.title, "Framing");
    check(post.source, x);
    check(Research.normalize("https://twitter.com/i/web/status/123?s=5&t=private#one"),
        "https://twitter.com/i/web/status/123#one");
    check(Research.normalize("https://x.com/search?s=7&t=week&utm_campaign=a"),
        "https://x.com/search?s=7&t=week");
    check(Research.normalize("https://t.co/abc?s=1&t=2"), "https://t.co/abc?s=1&t=2");

    String shortLink = "https://vm.tiktok.com/ABC/";
    Research clip = Research.parse("The pause (" + shortLink + "?_r=1&_t=secret).", null, null);
    check(clip.source, shortLink);
    check(clip.notes, "The pause");
    Research fallback = Research.parse("A two-part intro", "A two-part intro", shortLink + "?_r=1");
    check(fallback.source, shortLink);
    check(fallback.title, "");
    check(fallback.notes, "A two-part intro");
    check(Research.normalize("https://www.tiktok.com/@sam/video/987?share_app_id=1&share_link_id=x"
        + "&share_item_id=2&sender_device=ios&sender_web_id=abc&is_from_webapp=1&is_copy_url=1"
        + "&_r=1&_t=abc&lang=en#clip"), "https://www.tiktok.com/@sam/video/987?lang=en#clip");
    check(Research.normalize("https://instagram.com/reel/sample/?IgSh=a&fbclid=b&utm_source=c"),
        "https://instagram.com/reel/sample/");
    check(Research.normalize("https://threads.com/@sam/post/abc?ig_rid=a&igshid=c&view=list"),
        "https://threads.com/@sam/post/abc?view=list");
    check(Research.normalize("https://youtu.be/abc?si=secret&t=51&feature=shared&list=keep#more"),
        "https://youtu.be/abc?t=51&list=keep#more");
    check(Research.normalize("https://youtube.com/watch?v=ID&feature=embed&si=a&x=%2B+%20&x=b#t=2"),
        "https://youtube.com/watch?v=ID&feature=embed&x=%2B+%20&x=b#t=2");
    String foreign = "https://x.com.example.org/search?t=1&fbclid=z&utm_source=keep#p";
    check(Research.normalize(foreign), foreign);
    check(Research.parse("Test <" + x + ">", null, foreign).source, x);
    check(Research.parse("Test <" + x + ">", null, foreign).notes, "Test");
    check(Research.parse("First " + x + "\nAlso " + shortLink, null, null).notes,
        "First\nAlso " + shortLink);
    check(Research.parse("https://example.org/wiki/Test_(film)", "https://t.co/ABC", null).source,
        "https://example.org/wiki/Test_(film)");
    check(Research.parse("Just a thought", null, "content://photos/123").source, "");
    check(Research.parse("a".repeat(512001), null, null).notes, "");
    check(Research.parse(null, null, null).source, "");
    for (String invalid : new String[] {"", "https://x.com@other.org", "file:///private/data",
        "content://foo/media", "javascript:alert(1)", "https:///"}) {
      check(Research.label(invalid), "");
      check(Research.sourceName(invalid, false, false), "");
    }
    check(Research.normalize("https://threads.com/post?%69gsh=abc&x=1"), "https://threads.com/post?x=1");
    check(Research.title(x), "Post by @alex");
    check(Research.title("https://twitter.com/i/web/status/32"), "X link");
    check(Research.title("https://www.tiktok.com/@maya/video/32"), "TikTok by @maya");
    check(Research.title(shortLink), "TikTok link");
    check(Research.title("https://www.threads.net/@notes/post/abc"), "Threads by @notes");
    check(Research.title("https://instagram.com/reel/ABC"), "Instagram Reel");
    check(Research.title("https://www.reddit.com/r/footage/comments/123"), "Post in r/footage");
    check(Research.title("https://youtube.com/shorts/ABC"), "YouTube Short");
    check(Research.title("https://www.example.org/foo"), "example.org");
    assert Research.matches("Twitter", "X", "shot");
    assert !Research.matches("X", "example.org", "xylophone");
    assert Research.matches("tikTok", "TikTok", "caption");
    assert Research.matches("pacing", "TikTok", "Find a pattern", "Try this PACING");
    assert Research.matches("@alex", "X", Research.title(x));
    assert Research.matches("twitter", "TikTok", "Search Twitter later");
    assert !Research.matches("twitter", "TikTok", "Other caption");
    check(Research.sourceName(shortLink, false, false), "TikTok");
    check(Research.sourceName("", true, false), "Video");
    check(Research.sourceName(foreign, true, false), "x.com.example.org");
    check(Research.sourceName("", false, true), "Text");
    check(Research.sourceName("", false, false), "");
    check(Research.sourceName(x, true, true), "X");
    Research quote = Research.parse("Find a fresh angle.", null, null);
    assert quote.sharedText(false);
    check(Research.parse("Content: the intro", null, null).notes, "Content: the intro");
    check(Research.parse("A caption", x + "?s=23", null).source, x);
    assert !quote.sharedText(true);
    assert !clip.sharedText(false);
    assert !Research.parse("file:///tmp/sample.mp4", null, null).sharedText(false);
    assert !Research.parse("content://photos/1", null, null).sharedText(false);
    assert !Research.parse("   ", null, null).sharedText(false);
    System.out.println("Passed " + checks + " source, caption and URL checks plus Research filtering.");
  }
}
