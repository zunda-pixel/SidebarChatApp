import CoreGraphics
import Foundation
import ZeroKitCore

typealias Color = SIMD4<Float>

func rgb(_ hex: UInt32, _ alpha: Float = 1) -> Color {
    Color(Float((hex >> 16) & 255) / 255, Float((hex >> 8) & 255) / 255, Float(hex & 255) / 255, alpha)
}

func alpha(_ c: Color, _ a: Float) -> Color { Color(c.x, c.y, c.z, c.w * a) }
func clamp(_ x: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { min(max(x, lo), max(lo, hi)) }
func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: max(0, w), height: max(0, h))
}

struct Spring {
    var value: CGFloat
    var target: CGFloat
    var velocity: CGFloat = 0

    init(_ value: CGFloat = 0) {
        self.value = value
        self.target = value
    }

    var isActive: Bool { value != target || velocity != 0 }

    mutating func snap(_ v: CGFloat) {
        value = v
        target = v
        velocity = 0
    }

    @discardableResult
    mutating func step(_ dt: CGFloat, response: CGFloat = 16, damping: CGFloat = 1) -> Bool {
        guard isActive else { return false }
        let x = value - target
        let w = response
        if damping >= 1 {
            let b = velocity + w * x
            let e = exp(-w * dt)
            value = target + (x + b * dt) * e
            velocity = (velocity - w * b * dt) * e
        } else {
            let wd = w * sqrt(1 - damping * damping)
            let e = exp(-damping * w * dt)
            let c = cos(wd * dt)
            let s = sin(wd * dt)
            let b = (velocity + damping * w * x) / wd
            value = target + e * (x * c + b * s)
            velocity = e * ((-damping * w) * (x * c + b * s) + (-x * wd * s + b * wd * c))
        }
        if abs(value - target) < 0.0005 && abs(velocity) < 0.005 {
            snap(target)
        }
        return isActive
    }
}

enum ReadingPosition {
    case latest
    case oldest
    case history(id: Int, distanceFromBottom: CGFloat)
}

struct Scroll {
    var offset: CGFloat = 0
    var velocity: CGFloat = 0
    var maximum: CGFloat = 0
    var indicator: CGFloat = 0
    var dragging = false

    mutating func stop() { velocity = 0 }

    mutating func drag(by delta: CGFloat) {
        var d = delta
        if (offset < 0 && d < 0) || (offset > maximum && d > 0) { d *= 0.4 }
        offset += d
        indicator = 1.2
    }

    @discardableResult
    mutating func step(_ dt: CGFloat, reduceMotion: Bool) -> Bool {
        var active = false
        if indicator > 0 {
            indicator = max(0, indicator - dt)
            active = true
        }
        guard !dragging else { return active }
        if offset < 0 || offset > maximum {
            let edge = clamp(offset, 0, maximum)
            if reduceMotion {
                offset = edge
                velocity = 0
            } else {
                var s = Spring(offset)
                s.target = edge
                s.velocity = velocity
                s.step(dt, response: 18)
                offset = s.value
                velocity = s.velocity
            }
            return true
        }
        if abs(velocity) > 8 && !reduceMotion {
            offset += velocity * dt
            velocity *= pow(0.998, dt * 1000)
            indicator = max(indicator, 0.3)
            return true
        }
        velocity = 0
        return active
    }
}

struct Message {
    let id: Int
    let text: String
    let outgoing: Bool
    let sentAt: Date
    var meeting = false
    var deleted = false
    var removal = Spring(0)
}

struct Conversation {
    let id: Int
    var name: String
    var messages: [Message]
    var draft = TextEditorState()
    var scroll = Scroll()
    var reading: ReadingPosition = .latest
    var settings: [Bool] = [false, true, true, true, false]
    var sendShift = Spring(0)
    var sending: [Int: Spring] = [:]
    var sendSources: [Int: CGRect] = [:]

    var visibleMessages: [Message] { messages.filter { !$0.deleted } }
    var latest: String { messages.last(where: { !$0.deleted })?.text ?? "" }
    var phone: String {
        let number = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 100 }
        return String(format: "+1 (555) 01%02d", number)
    }
    var email: String { name.lowercased().split(separator: " ").joined(separator: ".") + "@example.com" }
}

enum Samples {
    static let names = [
        "Alex Morgan",
        "Jamie Chen",
        "Sam Rivera",
        "Jordan Park",
        "Avery Brooks",
        "Taylor Reed",
        "Casey Patel",
        "Riley Kim",
        "Morgan Shaw",
        "Cameron Lee",
        "Drew Foster",
        "Quinn Davis",
        "Reese Howard",
        "Rowan Bell",
        "Parker Scott",
        "Blair Nguyen",
        "Sage Allen",
        "Ellis Young",
        "Kendall Ross",
        "Skyler Hall",
        "Emery Ward",
        "Logan Hughes",
        "Finley Clark",
        "Hayden Cole",
        "Dylan Lewis",
        "Jules Diaz",
        "Robin Lane",
        "Milan Shah",
        "Arden Stone",
        "Wren Baker",
        "Ari Nair",
        "Remy Price",
        "Sidney Wood",
        "Toby Hill",
        "Shiloh Gray",
        "Noel Cruz",
        "Devon Owen",
        "Marley King",
        "Frankie Wells",
        "Harper Fox",
    ]

    static func conversations() -> [Conversation] {
        var nextID = 0
        let now = Date()
        return names.enumerated().map { index, title in
            var date = now.addingTimeInterval(-3600)
            func message(_ text: String, isOutgoing: Bool, opensMeetingPlace: Bool = false) -> Message {
                date = date.addingTimeInterval(60)
                nextID += 1
                return Message(id: nextID, text: text, outgoing: isOutgoing, sentAt: date, meeting: opensMeetingPlace)
            }
            let messages = [
    
            message("Welcome to \(title).", isOutgoing: false),
            message("Hi! What are your plans for the weekend?", isOutgoing: true),
            message(
                "I'm free on Saturday. A new cafe opened near the station. Want to try it?",
                isOutgoing: false
            ),
            message("Sounds good. Let's meet at the station entrance at 2 p.m.", isOutgoing: true),
            message("Sure. I'll send you the cafe's location.", isOutgoing: false),
            message("Thanks! I'm looking forward to it.", isOutgoing: true),
            message("Open Meeting Place", isOutgoing: false, opensMeetingPlace: true),
            message("Got it. Is that the north entrance?", isOutgoing: true),
            message("Yes, by the ticket machines.", isOutgoing: false),
            message("Perfect. I'll be coming by train.", isOutgoing: true),
            message("Which line are you taking?", isOutgoing: false),
            message("The express. It gets in at 1:52.", isOutgoing: true),
            message("That's plenty of time. The cafe is a five-minute walk.", isOutgoing: false),
            message("Do we need a reservation?", isOutgoing: true),
            message(
                "They don't take reservations, but there are usually seats after lunch.",
                isOutgoing: false
            ),
            message("Have you tried anything there yet?", isOutgoing: true),
            message("I had the lemon cake last week.", isOutgoing: false),
            message("That sounds good. I'll try a slice.", isOutgoing: true),
            message("They make their own iced tea, too.", isOutgoing: false),
            message("Let's grab a table outside if it's sunny.", isOutgoing: true),
            message("Good idea. There's a covered patio if it rains.", isOutgoing: false),
            message("Want to stop by the bookstore afterward?", isOutgoing: true),
            message("Sure. I have a book to pick up there.", isOutgoing: false),
            message("What did you order?", isOutgoing: true),
            message("A guide to walking trails around the city.", isOutgoing: false),
            message("Bring it along. We can pick a trail for next time.", isOutgoing: true),
            message("Will do. See you Saturday!", isOutgoing: false),
            message("See you at two!", isOutgoing: true)
            ]
            return Conversation(id: index, name: title, messages: messages)
        }
    }
}
