package com.bigosoft.paperprompter;

import android.app.job.*;
import android.content.ComponentName;
import android.content.Context;

/** One network-constrained retry for the entire durable outbox. No foreground service. */
public final class MacRetry extends JobService {
  private static final int JOB = 48571;
  private JobParameters active;

  static void update(Context context, MacDelivery mac) {
    JobScheduler scheduler = context.getSystemService(JobScheduler.class);
    if (scheduler == null) return;
    if (mac.pending() == 0) {
      scheduler.cancel(JOB);
    } else if (scheduler.getPendingJob(JOB) == null) {
      // A scheduler quota can defer this. Opening the app or tapping Retry also flushes.
      try {
        scheduler.schedule(new JobInfo.Builder(JOB, new ComponentName(context, MacRetry.class))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setMinimumLatency(30000)
            .setBackoffCriteria(30000, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
            .build());
      } catch (IllegalStateException ignored) {}
    }
  }

  @Override public boolean onStartJob(JobParameters params) {
    active = params;
    MacDelivery mac = new MacDelivery(this);
    mac.flush(result -> {
      if (active == params) {
        active = null;
        jobFinished(params, mac.pending() > 0);
      }
    });
    return true;
  }

  @Override public boolean onStopJob(JobParameters params) {
    if (active == params) active = null;
    return new MacDelivery(this).pending() > 0;
  }
}
