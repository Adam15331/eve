#if TESTING
import Foundation

enum ClapTests {
    static func run(_ t: (String, Bool) -> Void) {
        func opens(_ claps: [(at: Double, loud: Double)], tail: Double = 0.006) -> Int {
            var ear = ClapEar(rate: 48000), n = 0
            for i in 0..<144_000 { let s = Double(i) / 48000; var x = Double.random(in: -0.002...0.002)
                for c in claps where s >= c.at { x += c.loud * Double.random(in: -1...1) * exp(-(s - c.at) / tail) }
                if ear.hear(Float(max(-1, min(1, x)))) { n += 1 } }
            return n
        }
        t("clap: two", opens([(1.2, 0.5), (1.55, 0.4)]) == 1); t("clap: one", opens([(1.2, 0.5)]) == 0)
        t("clap: three", opens([(1.2, 0.5), (1.5, 0.5), (1.8, 0.5)]) == 0); t("clap: too far apart", opens([(1.2, 0.5), (2.3, 0.5)]) == 0)
        t("clap: too quiet", opens([(1.2, 0.02), (1.5, 0.02)]) == 0); t("clap: long noises", opens([(1.2, 0.5), (1.6, 0.5)], tail: 0.2) == 0)
        let p = NSTemporaryDirectory() + "eve-lock-\(getpid())", a = open(p, O_CREAT | O_RDWR, 0o600), b = open(p, O_RDWR)
        t("clap: mic free", !Clap.taken(b)); _ = flock(a, LOCK_EX | LOCK_NB); t("clap: Eve is up", Clap.taken(b)); close(a); t("clap: Eve went away", !Clap.taken(b)); close(b); unlink(p)
    }
}
#endif
