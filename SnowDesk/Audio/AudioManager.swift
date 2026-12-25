import AVFoundation

/// Owns the audio engine. It runs only while sound is enabled and there is something to hear.
@MainActor
final class AudioManager {
    private var engine: AVAudioEngine?
    private var synth: SoundSynthesizer?
    private var landing: Float = 0
    private var avalanche: Float = 0
    private var steam: Float = 0
    private var quietSince: Double?
    private var token: NSObjectProtocol?

    private func start() {
        guard engine == nil else { return }
        let e = AVAudioEngine()
        let rate = e.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let s = SoundSynthesizer(sampleRate: rate)
        let node = AVAudioSourceNode(format: format, renderBlock: Self.block(s))
        e.attach(node)
        e.connect(node, to: e.mainMixerNode, format: format)
        do { try e.start() } catch {
            NSLog("SnowDesk: audio unavailable: \(error.localizedDescription)")
            return
        }
        engine = e
        synth = s
        // Headphones plugged in or out: rebuild for the new device on the next frame.
        token = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    /// Built outside the main actor, because Core Audio calls it on its own thread.
    private nonisolated static func block(_ s: SoundSynthesizer) -> AVAudioSourceNodeRenderBlock {
        { _, _, frames, list in
            let b = UnsafeMutableAudioBufferListPointer(list)
            guard b.count >= 2, let l = b[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = b[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            s.render(frames: Int(frames), left: l, right: r)
            return noErr
        }
    }

    func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        engine?.stop()
        engine = nil
        synth = nil
        quietSince = nil
    }

    /// Called once per frame.
    func update(_ sim: SimulationEngine, tool: (ToolKind, ToolState, ToolReadout)?, settings: AppSettings, audible: Bool, now: Double, dt: Float) {
        let events = sim.events
        sim.events = SimulationEvents()
        let on = settings.sound.enabled && audible && !settings.preset.isSilent
        // Impacts decay on their own; new ones top them up.
        landing = max(landing * exp(-dt * 9), min(1, events.landing / 260))
        avalanche = max(avalanche * exp(-dt * 2.2), min(1, events.avalanche / 900))
        steam = max(steam * exp(-dt * 3), min(1, events.melting / 60))

        if on { start() }
        guard let synth else { return }
        let s = settings.sound
        synth.setMaster(on ? s.master : 0)
        let w = simd_length(sim.wind.velocity)
        synth.set(.wind, level: sim.isSnowing ? s.wind * clamp(0.12 + w / 260, 0, 1) : 0, pitch: 0.8 + min(1, w / 320))
        synth.set(.landing, level: landing * s.effects)
        synth.set(.avalanche, level: avalanche * s.effects)
        synth.set(.steam, level: steam * s.effects)
        let out = tool.flatMap { ToolAudioController.voice(for: $0.0, state: $0.1, readout: $0.2) }
        for v in [Voice.blower, .flame, .brush, .scrape, .vacuum, .dryer, .spray] {
            if let out, let tool, out.voice == v { synth.set(v, level: out.level * s.volume(for: tool.0), pitch: out.pitch) } else { synth.set(v, level: 0) }
        }
        // Let the fade-out finish, then release the audio hardware.
        if !on {
            if let q = quietSince { if now - q > 1 { stop() } } else { quietSince = now }
        } else { quietSince = nil }
    }
}
