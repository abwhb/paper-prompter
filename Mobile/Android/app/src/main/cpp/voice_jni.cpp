#include <jni.h>
#include <whisper.h>
#include <algorithm>
#include <memory>
#include <string>
#include <thread>
#include <vector>

extern "C" JNIEXPORT jbyteArray JNICALL
Java_com_bigosoft_paperprompter_OfflineWhisper_recognize(
        JNIEnv *env, jclass, jobject model, jshortArray samples, jstring language) {
    // Never pin a Java array across model loading or inference.
    try {
        if (!model || !samples || !language) return nullptr;
        const auto size = env->GetDirectBufferCapacity(model);
        auto *bytes = env->GetDirectBufferAddress(model);
        const auto count = env->GetArrayLength(samples);
        if (!bytes || size <= 0 || count <= 0 || count > 180 * WHISPER_SAMPLE_RATE) return nullptr;
        const auto chars = env->GetStringUTFChars(language, nullptr);
        if (!chars) return nullptr;
        const std::string lang(chars);
        env->ReleaseStringUTFChars(language, chars);
        if (lang != "auto" && whisper_lang_id(lang.c_str()) < 0) return nullptr;

        std::vector<float> audio(count);
        jshort buffer[2048];
        for (int i = 0; i < count; i += 2048) {
            const int n = std::min(2048, count - i);
            env->GetShortArrayRegion(samples, i, n, buffer);
            if (env->ExceptionCheck()) return nullptr;
            for (int k = 0; k < n; ++k) audio[i + k] = buffer[k] / 32768.0f;
        }

        auto options = whisper_context_default_params();
        options.use_gpu = false;
        std::unique_ptr<whisper_context, decltype(&whisper_free)> ctx(
            whisper_init_from_buffer_with_params(bytes, size, options), whisper_free);
        if (!ctx) return nullptr;

        auto params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
        params.language = lang.c_str();
        params.translate = false;
        params.n_threads = std::clamp(std::thread::hardware_concurrency(), 1u, 4u);
        params.print_progress = params.print_realtime = params.print_timestamps = false;
        params.no_context = true;
        params.suppress_nst = true;
        if (whisper_full(ctx.get(), params, audio.data(), count) != 0) return nullptr;

        std::string transcript;
        for (int i = 0; i < whisper_full_n_segments(ctx.get()); ++i) {
            const char *text = whisper_full_get_segment_text(ctx.get(), i);
            if (text) transcript += text;
        }
        // Whisper emits standard UTF-8. JNI NewStringUTF expects modified UTF-8.
        auto result = env->NewByteArray(static_cast<jsize>(transcript.size()));
        if (result && !transcript.empty())
            env->SetByteArrayRegion(result, 0, static_cast<jsize>(transcript.size()),
                                    reinterpret_cast<const jbyte *>(transcript.data()));
        return result;
    } catch (...) {
        return nullptr;
    }
}
