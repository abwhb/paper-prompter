package com.bigosoft.paperprompter;

import java.io.UnsupportedEncodingException;
import java.net.URI;
import java.net.URISyntaxException;
import java.net.URLDecoder;
import java.util.Locale;
import java.util.Set;
import java.util.StringJoiner;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Read only the text handed to us. Never resolve short links or fetch previews. */
final class Research {
  private static final Pattern LINK = Pattern.compile("(?i)https?://[^\\s<>\"“”]+");
  private static final Pattern STATUS =
      Pattern.compile("/(?:[^/]+|i/web)/status/[0-9]+(?:/.*)?");
  private static final Set<String> TIKTOK = Set.of("_r", "_t", "share_app_id", "share_link_id",
      "share_item_id", "sender_device", "sender_web_id", "is_from_webapp", "is_copy_url");
  private static final Set<String> META = Set.of("igsh", "igshid", "ig_rid");

  final String title, source, notes;

  private Research(String title, String source, String notes) {
    this.title = title;
    this.source = source;
    this.notes = notes;
  }

  private static URI web(String raw) {
    try {
      URI url = new URI(raw);
      return ("https".equalsIgnoreCase(url.getScheme()) || "http".equalsIgnoreCase(url.getScheme()))
              && url.getHost() != null && url.getRawUserInfo() == null
          ? url : null;
    } catch (URISyntaxException ignored) {
      return null;
    }
  }

  boolean sharedText(boolean hasVideo) {
    return source.isEmpty() && !notes.isEmpty() && !hasVideo;
  }

  static String sourceName(String raw, boolean hasVideo, boolean sharedText) {
    String name = raw.isEmpty() ? "" : label(raw);
    if (!name.isEmpty())
      return name;
    if (hasVideo)
      return "Video";
    return sharedText ? "Text" : "";
  }

  private static boolean domain(String host, String base) {
    return host.equals(base) || host.endsWith("." + base);
  }

  private static String platform(URI uri) {
    String h = uri.getHost().toLowerCase(Locale.ROOT);
    if (domain(h, "x.com") || domain(h, "twitter.com") || domain(h, "t.co"))
      return "X";
    if (domain(h, "tiktok.com")) return "TikTok";
    if (domain(h, "instagram.com")) return "Instagram";
    if (domain(h, "threads.net") || domain(h, "threads.com")) return "Threads";
    if (domain(h, "youtube.com") || domain(h, "youtu.be")) return "YouTube";
    if (domain(h, "reddit.com") || domain(h, "redd.it")) return "Reddit";
    if (domain(h, "linkedin.com") || domain(h, "lnkd.in")) return "LinkedIn";
    if (domain(h, "facebook.com") || domain(h, "fb.watch")) return "Facebook";
    if (domain(h, "pinterest.com") || domain(h, "pin.it")) return "Pinterest";
    if (domain(h, "bsky.app")) return "Bluesky";
    return "";
  }

  static String label(String raw) {
    URI uri = web(raw);
    if (uri == null)
      return "";
    String site = platform(uri);
    if (!site.isEmpty())
      return site;
    String host = uri.getHost().toLowerCase(Locale.ROOT);
    return host.startsWith("www.") ? host.substring(4) : host;
  }

  // A locally derived fallback when the sender omitted a title or caption.
  static String title(String raw) {
    URI uri = web(raw);
    if (uri == null)
      return raw;
    String[] path = uri.getRawPath().split("/", 4);
    String site = platform(uri);
    if (site.isEmpty())
      return label(raw);
    if (site.equals("X") && path.length == 4 && path[2].equals("status")
        && !path[1].equals("i") && path[1].matches("[A-Za-z0-9_]{1,15}"))
      return "Post by @" + path[1];
    if ((site.equals("TikTok") || site.equals("Threads")) && path.length >= 2
        && path[1].matches("@[A-Za-z0-9_.]{1,40}"))
      return site + " by " + path[1];
    if (site.equals("Instagram"))
      return uri.getRawPath().contains("/reel/") ? "Instagram Reel" : "Instagram post";
    if (site.equals("YouTube") && uri.getRawPath().startsWith("/shorts/"))
      return "YouTube Short";
    if (site.equals("Reddit") && path.length >= 3 && path[1].equals("r")
        && path[2].matches("[A-Za-z0-9_]{1,40}"))
      return "Post in r/" + path[2];
    return site + " link";
  }

  static boolean matches(String query, String site, String... fields) {
    String text = query.trim().toLowerCase(Locale.ROOT);
    if (text.equals("x"))
      return site.equals("X");
    if (text.equals("twitter") && site.equals("X"))
      return true;
    if (text.isEmpty() || site.toLowerCase(Locale.ROOT).contains(text))
      return true;
    for (String field : fields)
      if (field.toLowerCase(Locale.ROOT).contains(text))
        return true;
    return false;
  }

  private static boolean tracking(String platform, String part, boolean status) {
    int eq = part.indexOf('=');
    String key = eq < 0 ? part : part.substring(0, eq);
    if (key.indexOf('%') >= 0) {
      try {
        key = URLDecoder.decode(key, "UTF-8");
      } catch (UnsupportedEncodingException | IllegalArgumentException ignored) {
        return false;
      }
    }
    key = key.toLowerCase(Locale.ROOT);
    if (key.startsWith("utm_") || key.equals("fbclid"))
      return true;
    switch (platform) {
      case "TikTok": return TIKTOK.contains(key);
      case "Instagram":
      case "Threads": return META.contains(key);
      case "X": return status && (key.equals("s") || key.equals("t"));
      case "YouTube": return key.equals("si") || part.equalsIgnoreCase("feature=shared");
      default: return false;
    }
  }

  // Keep the original spelling, encoding, order, duplicates, timestamps and fragment.
  static String normalize(String raw) {
    URI uri = web(raw);
    if (uri == null || uri.getRawQuery() == null)
      return raw;
    String site = platform(uri);
    if (site.isEmpty())
      return raw;
    boolean status = STATUS.matcher(uri.getRawPath()).matches();
    StringJoiner kept = new StringJoiner("&");
    boolean changed = false;
    for (String field : uri.getRawQuery().split("&", -1)) {
      if (tracking(site, field, status))
        changed = true;
      else
        kept.add(field);
    }
    if (!changed)
      return raw;
    int fragment = raw.indexOf('#');
    return raw.substring(0, raw.indexOf('?')) + (kept.length() > 0 ? "?" + kept : "")
        + (fragment == -1 ? "" : raw.substring(fragment));
  }

  private static String bounded(CharSequence value) {
    return value == null || value.length() > 512000 ? "" : value.toString().trim();
  }

  static Research parse(CharSequence text, CharSequence heading, String clipLink) {
    String notes = bounded(text);
    String title = bounded(heading);
    if (notes.regionMatches(true, 0, "file://", 0, 7)
        || notes.regionMatches(true, 0, "content://", 0, 10))
      notes = "";
    String source = "";
    Matcher m = LINK.matcher(notes);
    while (m.find()) {
      String raw = m.group();
      // Some posts quote or surround the URL with punctuation.
      int left = m.start(), right = m.end();
      int end = raw.length();
      if (left > 0 || right < notes.length()) {
        while (end > 0 && ".,;!?".indexOf(raw.charAt(end - 1)) != -1)
          end--;
      }
      if (left > 0) {
        char wrap = notes.charAt(left - 1);
        if (wrap == '(' && raw.charAt(end - 1) == ')') {
          left--;
          end--;
        } else if (right < notes.length()) {
          char close = notes.charAt(right);
          if ((wrap == '<' && close == '>') || (wrap == '"' && close == '"')
              || (wrap == '“' && close == '”')) {
            left--;
            right++;
          }
        }
      }
      raw = raw.substring(0, end);
      if (web(raw) != null) {
        source = normalize(raw);
        String prefix = notes.substring(0, left).trim();
        String suffix = notes.substring(right).trim();
        String separator = (left > 0 && notes.charAt(left - 1) == '\n')
                || (right < notes.length() && notes.charAt(right) == '\n') ? "\n" : " ";
        notes = prefix.isEmpty() ? suffix : suffix.isEmpty() ? prefix : prefix + separator + suffix;
        break;
      }
    }
    if (source.isEmpty() && clipLink != null && clipLink.length() <= 512000 && web(clipLink) != null)
      source = normalize(clipLink);
    if (source.isEmpty() && !title.isEmpty() && web(title) != null)
      source = normalize(title);
    if (title.equals(notes) || title.length() > 512 || LINK.matcher(title).find())
      title = "";
    return new Research(title, source, notes);
  }
}
