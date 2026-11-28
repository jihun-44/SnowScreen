// The bridge between Kotlin (com.snowscreen.app.Native) and the shared simulation.
#include <jni.h>
#include <algorithm>
#include <memory>
#include <vector>
#include "snow.hpp"

namespace {

struct Session {
    snow::World world;
    snow::Polling polling;
    snow::DrawList list;
    std::vector<float> packed;
};

Session* session(jlong handle) { return reinterpret_cast<Session*>(handle); }

std::vector<snow::Snapshot> snapshots(JNIEnv* env, jlongArray ids, jfloatArray frames) {
    const jsize count = env->GetArrayLength(ids);
    std::vector<jlong> id(count);
    std::vector<jfloat> f(count * 4);
    env->GetLongArrayRegion(ids, 0, count, id.data());
    env->GetFloatArrayRegion(frames, 0, count * 4, f.data());
    std::vector<snow::Snapshot> out;
    for (jsize i = 0; i < count; ++i)
        out.push_back({static_cast<uint64_t>(id[i]), {f[i * 4], f[i * 4 + 1], f[i * 4 + 2], f[i * 4 + 3]}});
    return out;
}

void pack(std::vector<float>& out, const std::vector<snow::Sprite>& sprites, uint32_t start, uint32_t count) {
    out.push_back(static_cast<float>(count));
    for (uint32_t i = start; i < start + count; ++i) {
        const snow::Sprite& s = sprites[i];
        out.insert(out.end(), {s.x, s.y, s.size, s.angle, s.alpha, static_cast<float>(s.kind)});
    }
}

}  // namespace

#define NATIVE(type, name) extern "C" JNIEXPORT type JNICALL Java_com_snowscreen_app_Native_##name

NATIVE(jlong, create)(JNIEnv*, jobject, jfloat width, jfloat height, jfloat topInset, jlong seed, jint amount) {
    auto* s = new Session{snow::World(width, height, topInset, static_cast<uint64_t>(seed),
                                      static_cast<snow::Amount>(amount)), {}, {}, {}};
    return reinterpret_cast<jlong>(s);
}
NATIVE(void, destroy)(JNIEnv*, jobject, jlong h) { delete session(h); }
NATIVE(void, step)(JNIEnv*, jobject, jlong h, jfloat dt) { session(h)->world.step(dt); }
NATIVE(void, blow)(JNIEnv*, jobject, jlong h) { session(h)->world.blow(); }
NATIVE(void, settle)(JNIEnv*, jobject, jlong h) { session(h)->world.settle(); session(h)->polling.force(); }
NATIVE(void, setAmount)(JNIEnv*, jobject, jlong h, jint amount) { session(h)->world.setAmount(static_cast<snow::Amount>(amount)); }
NATIVE(void, setPiles)(JNIEnv*, jobject, jlong h, jboolean on) { session(h)->world.setPilesSnow(on); }
NATIVE(void, windowsChanged)(JNIEnv*, jobject, jlong h) { session(h)->polling.force(); }
NATIVE(jboolean, shouldRead)(JNIEnv*, jobject, jlong h, jdouble now) { return session(h)->polling.shouldRead(now, false); }
NATIVE(jboolean, isQuick)(JNIEnv*, jobject, jlong h, jdouble now) { return session(h)->polling.isQuick(now); }

NATIVE(void, sync)(JNIEnv* env, jobject, jlong h, jlongArray ids, jfloatArray frames, jdouble now) {
    Session* s = session(h);
    if (s->world.sync(snapshots(env, ids, frames), false, s->polling.stale)) s->polling.noteMovement(now);
}

NATIVE(jboolean, nothingToSee)(JNIEnv* env, jobject, jlongArray ids, jfloatArray frames, jfloat width, jfloat height,
                               jfloat top, jfloat bottom) {
    const auto windows = snapshots(env, ids, frames);
    return snow::hasFullScreen(windows, {0, 0, width, height}) ||
           snow::hidesAllSnow(windows, {0, top, width, height - top - bottom}, top);
}

// [behind sprites][window count] then per window: frame(4), crest, outline count, outline xy..., rider sprites.
// A sprite list is: count, then x y size angle alpha kind for each.
NATIVE(jfloatArray, draw)(JNIEnv* env, jobject, jlong h) {
    Session* s = session(h);
    snow::buildDrawList(s->world, s->list);
    auto& out = s->packed;
    out.clear();
    pack(out, s->list.behind, 0, static_cast<uint32_t>(s->list.behind.size()));
    out.push_back(static_cast<float>(s->list.windows.size()));
    for (const snow::WindowDraw& w : s->list.windows) {
        out.insert(out.end(), {w.frame.x, w.frame.y, w.frame.w, w.frame.h, w.crest, static_cast<float>(w.outlineCount)});
        for (uint32_t i = w.outlineStart; i < w.outlineStart + w.outlineCount; ++i)
            out.insert(out.end(), {s->list.outline[i].x, s->list.outline[i].y});
        pack(out, s->list.riders, w.riderStart, w.riderCount);
    }
    jfloatArray result = env->NewFloatArray(static_cast<jsize>(out.size()));
    if (result) env->SetFloatArrayRegion(result, 0, static_cast<jsize>(out.size()), out.data());
    return result;
}

NATIVE(jbyteArray, sprite)(JNIEnv* env, jobject, jint kind) {
    const auto pixels = snow::sprite(static_cast<snow::Kind>(kind));
    jbyteArray result = env->NewByteArray(static_cast<jsize>(pixels.size()));
    if (result) env->SetByteArrayRegion(result, 0, static_cast<jsize>(pixels.size()), reinterpret_cast<const jbyte*>(pixels.data()));
    return result;
}
