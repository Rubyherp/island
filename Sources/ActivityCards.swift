import AppKit
import SwiftUI
import QuartzCore

struct ActivityCard: Identifiable {
    enum Kind { case power, output, timer, calendar, download }
    let id = UUID()
    let kind: Kind
    let title: String
    let detail: String
    var url: URL? = nil
    var calendarURL: URL? = nil
    var symbol: String {
        if kind == .calendar && url != nil { return "video.fill" }
        switch kind {
        case .power: return "bolt.fill"
        case .output: return "airplay.audio"
        case .timer: return "checkmark.circle.fill"
        case .calendar: return "calendar.badge.clock"
        case .download: return "arrow.down.circle.fill"
        }
    }
}

/// A separate transient surface never replaces controls being used in Island.
final class ActivityPresenter {
    private(set) var panel: NSPanel?
    private var dismissal: DispatchWorkItem?
    private var generation = 0
    private var current: ActivityCard?
    var onAction: ((ActivityCard) -> Void)?
    func show(_ card: ActivityCard, below frame: NSRect, color: Color) {
        dismiss()
        current = card
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear
        window.level = .statusBar; window.hasShadow = true; window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = NSHostingView(rootView: ActivityCardView(card: card, color: color, action: { [weak self] in
            self?.onAction?(card); self?.dismiss()
        }, dismiss: { [weak self] in self?.dismiss() }, hover: { [weak self] inside in
            if inside { self?.dismissal?.cancel() } else { self?.scheduleDismissal() }
        }))
        panel = window; position(below: frame); window.orderFrontRegardless(); scheduleDismissal()
    }
    func position(below frame: NSRect, animated: Bool = false) {
        let target = NSRect(x: frame.midX - 160, y: frame.minY - 78, width: 320, height: 70)
        if animated, let panel, panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.85, 0.25, 1)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel?.setFrame(target, display: true)
        }
    }
    private func scheduleDismissal() {
        dismissal?.cancel()
        let revision = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == revision else { return }
            self.dismiss()
        }
        dismissal = work; DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
    func dismiss() {
        generation += 1; dismissal?.cancel(); dismissal = nil
        panel?.close(); panel = nil; current = nil
    }
}

struct ActivityCardView: View {
    let card: ActivityCard
    let color: Color
    let action: () -> Void
    let dismiss: () -> Void
    let hover: (Bool) -> Void
    @State private var appeared = false
    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: card.symbol).font(.system(size: 20)).foregroundStyle(color).frame(width: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        Text(card.detail).font(.system(size: 10)).foregroundStyle(.gray)
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(action: dismiss) { Image(systemName: "xmark").frame(width: 25, height: 30) }
                .buttonStyle(.plain).foregroundStyle(.gray).accessibilityLabel("Dismiss activity")
        }.padding(13).frame(width: 320, height: 70)
            .background(.black, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.12)))
            .scaleEffect(appeared ? 1 : 0.92, anchor: .top)
            .offset(y: appeared ? 0 : -8)
            .opacity(appeared ? 1 : 0)
            .onAppear {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { appeared = true }
            }
            .onHover(perform: hover).environment(\.colorScheme, .dark)
    }
}
