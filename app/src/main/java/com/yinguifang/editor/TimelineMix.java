package com.yinguifang.editor;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Audible clips and their shared project coordinates, captured when transport or export starts. */
final class TimelineMix {
    final List<Track> audible;
    final long headFrames;
    final long duration;
    final boolean smartBlend;

    TimelineMix(List<Track> audible, long headFrames, long duration, boolean smartBlend) {
        this.audible = Collections.unmodifiableList(new ArrayList<>(audible));
        this.headFrames = headFrames;
        this.duration = duration;
        this.smartBlend = smartBlend;
    }

    static TimelineMix audition(Track draft) {
        return new TimelineMix(Collections.singletonList(draft), 0, draft.duration(), false);
    }
}
