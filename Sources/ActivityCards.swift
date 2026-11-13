import AppKit
import SwiftUI
import QuartzCore

struct ActivityCard: Identifiable {
    enum Kind { case power, output, timer, calendar, download, system }
    let id = UUID()
    let kind: Kind
    let title: String
    let detail: String
    var url: URL? = nil
    var calendarURL: URL? = nil
    var customSymbol: String? = nil
    var actionLabel: String? = nil
    var symbol: String {
        if let customSymbol, !customSymbol.isEmpty { return customSymbol }
        if kind == .calendar && url != nil { return "video.fill" }
        switch kind {
        case .power: return "bolt.fill"
        case .output: return "airplay.audio"
        case .timer: return "checkmark.circle.fill"
        case .calendar: return "calendar.badge.clock"
        case .download: return "arrow.down.circle.fill"
        case .system: return "cpu.fill"
        }
    }
    var resolvedActionLabel: String? {
        if let actionLabel, !actionLabel.isEmpty { return actionLabel }
        if kind == .calendar && url != nil { return "Join" }
        if kind == .output { return "Mixer" }
        if kind == .system { return "Inspect" }
        return nil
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
        let target = NSRect(x: frame.midX - 166, y: frame.minY - 76, width: 332, height: 68)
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
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(color.opacity(0.14))
                        Image(systemName: card.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(color)
                    }
                    .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                        Text(card.detail).font(.system(size: 9.5)).foregroundStyle(.gray)
                    }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let pillLabel = card.resolvedActionLabel {
                Button(action: action) {
                    Text(pillLabel)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 9)
                        .frame(height: 23)
                        .background(color, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(pillLabel) \(card.title)")
            }
            Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 22, height: 30) }
                .buttonStyle(.plain).foregroundStyle(.gray).accessibilityLabel("Dismiss activity")
        }.padding(.horizontal, 12).padding(.vertical, 10).frame(width: 332, height: 68)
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
