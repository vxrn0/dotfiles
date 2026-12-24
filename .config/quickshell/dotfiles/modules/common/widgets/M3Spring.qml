import QtQuick

/**
 * Exact closed-form Material 3 Expressive spring solver driven by Qt 6 FrameAnimation.
 * Matches Android 16 / Jetpack Compose MotionScheme.expressive() physics tokens
 * and preserves velocity across mid-flight target interruptions.
 */
QtObject {
    id: root

    // Presets: "fastSpatial", "defaultSpatial", "slowSpatial",
    //          "fastEffects", "defaultEffects", "slowEffects", or "" for custom values.
    property string preset: "defaultSpatial"
    property real stiffness: 380.0
    property real dampingRatio: 0.8
    property real visibilityThreshold: 0.001

    property real target: 0.0
    property real value: 0.0
    property real velocity: 0.0
    readonly property bool running: _frameAnim.running

    signal settled()

    property bool _initialized: false

    readonly property real _effectiveStiffness: {
        switch (root.preset) {
        case "fastSpatial": return 800.0;
        case "defaultSpatial": return 380.0;
        case "slowSpatial": return 200.0;
        case "fastEffects": return 3800.0;
        case "defaultEffects": return 1600.0;
        case "slowEffects": return 800.0;
        default: return root.stiffness;
        }
    }

    readonly property real _effectiveDampingRatio: {
        switch (root.preset) {
        case "fastSpatial": return 0.6;
        case "defaultSpatial": return 0.8;
        case "slowSpatial": return 0.8;
        case "fastEffects": return 1.0;
        case "defaultEffects": return 1.0;
        case "slowEffects": return 1.0;
        default: return root.dampingRatio;
        }
    }

    // Matches AndroidX SpringForce.VELOCITY_THRESHOLD_MULTIPLIER (62.5)
    readonly property real _velocityThreshold: root.visibilityThreshold * 62.5

    // Sets current value/velocity without breaking an existing binding on `target`.
    function resetTo(newValue) {
        root.value = newValue;
        root.velocity = 0.0;
        if (root._initialized && Math.abs(root.value - root.target) > root.visibilityThreshold) {
            _frameAnim.running = true;
        } else {
            _frameAnim.running = false;
        }
    }

    function stopAtTarget() {
        root.value = root.target;
        root.velocity = 0.0;
        _frameAnim.running = false;
    }

    function _step(dt) {
        const k = root._effectiveStiffness;
        const zeta = root._effectiveDampingRatio;
        if (k <= 0.0) {
            root.stopAtTarget();
            root.settled();
            return;
        }

        const x0 = root.value - root.target;
        const v0 = root.velocity;
        const wn = Math.sqrt(k);
        let x = 0.0;
        let v = 0.0;

        if (zeta < 1.0) {
            // Underdamped (Spatial springs)
            const wd = wn * Math.sqrt(1.0 - zeta * zeta);
            const sigma = zeta * wn;
            const e = Math.exp(-sigma * dt);
            const c = Math.cos(wd * dt);
            const s = Math.sin(wd * dt);
            const a = x0;
            const b = (v0 + sigma * x0) / wd;
            x = e * (a * c + b * s);
            v = e * ((-sigma * a + wd * b) * c + (-sigma * b - wd * a) * s);
        } else if (zeta > 1.0) {
            // Overdamped
            const gamma = wn * Math.sqrt(zeta * zeta - 1.0);
            const r1 = -zeta * wn + gamma;
            const r2 = -zeta * wn - gamma;
            const b = (v0 - r1 * x0) / (r2 - r1);
            const a = x0 - b;
            const e1 = Math.exp(r1 * dt);
            const e2 = Math.exp(r2 * dt);
            x = a * e1 + b * e2;
            v = a * r1 * e1 + b * r2 * e2;
        } else {
            // Critically damped (Effects springs)
            const r = -wn;
            const e = Math.exp(r * dt);
            const a = x0;
            const b = v0 + wn * x0;
            x = (a + b * dt) * e;
            v = (r * a + b + r * b * dt) * e;
        }

        if (Math.abs(x) <= root.visibilityThreshold && Math.abs(v) <= root._velocityThreshold) {
            root.value = root.target;
            root.velocity = 0.0;
            _frameAnim.running = false;
            root.settled();
            return;
        }

        root.value = root.target + x;
        root.velocity = v;
    }

    property FrameAnimation _frameAnim: FrameAnimation {
        running: false
        onTriggered: {
            const dt = Math.min(Math.max(frameTime, 0.0), 0.05);
            if (dt > 0.0)
                root._step(dt);
        }
    }

    onTargetChanged: {
        if (!root._initialized)
            return;
        if (Math.abs(root.value - root.target) > root.visibilityThreshold
                || Math.abs(root.velocity) > root._velocityThreshold) {
            _frameAnim.running = true;
        }
    }

    Component.onCompleted: {
        root.value = root.target;
        root.velocity = 0.0;
        root._initialized = true;
    }
}
