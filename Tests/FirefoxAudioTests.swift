import AppKit
import CoreAudio
import Darwin

@main
struct FirefoxAudioTests {
    static func main() {
        _ = NSApplication.shared
        let objects = AudioSpectrum.firefoxProcesses()
        assert(objects == objects.sorted() && Set(objects).count == objects.count)
        for object in objects {
            var pid = pid_t(0), size = UInt32(MemoryLayout<pid_t>.size)
            var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            assert(AudioObjectGetPropertyData(object, &address, 0, nil, &size, &pid) == noErr)
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            assert(proc_pidpath(pid, &path, UInt32(path.count)) > 0)
            let executable = String(cString: path)
            assert(executable.contains("/Firefox.app/Contents/"), "Selected an unrelated app: \(executable)")
            print("Firefox audio process \(pid): \(executable)")
        }
        let spectrum = AudioSpectrum()
        spectrum.update(player: "Firefox", playing: true, enabled: false)
        assert(!spectrum.receivingAudio && spectrum.levels.allSatisfy { $0 == 0 })
        spectrum.update(player: "Firefox", playing: false, enabled: true)
        assert(!spectrum.receivingAudio && spectrum.levels.allSatisfy { $0 == 0 })
        spectrum.stop()
        print("PASS: Firefox-only audio process selection (\(objects.count) found), disabled/paused silence, stop")
    }
}
