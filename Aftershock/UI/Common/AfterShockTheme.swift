//
//  AfterShockTheme.swift
//  Aftershock
//
//  Shared Android Holo Light color palette, ActionBar styling, crisp vector Holo icons,
//  and HoloButton components matching the AfterShock Android app layout.
//

import UIKit

enum AfterShockTheme {

    // MARK: - Android AfterShock Holo Light Palette

    static let actionBarBackground = UIColor(red: 230.0 / 255.0, green: 230.0 / 255.0, blue: 230.0 / 255.0, alpha: 1.0) // #E6E6E6
    static let actionBarBorder     = UIColor(red: 194.0 / 255.0, green: 194.0 / 255.0, blue: 194.0 / 255.0, alpha: 1.0) // #C2C2C2
    static let actionBarIconTint   = UIColor(red: 96.0 / 255.0,  green: 96.0 / 255.0,  blue: 96.0 / 255.0,  alpha: 1.0) // #606060

    static let screenBackground    = UIColor(red: 243.0 / 255.0, green: 243.0 / 255.0, blue: 243.0 / 255.0, alpha: 1.0) // #F3F3F3
    static let listBackground      = UIColor(red: 246.0 / 255.0, green: 246.0 / 255.0, blue: 246.0 / 255.0, alpha: 1.0) // #F6F6F6
    static let cellSelected        = UIColor(red: 224.0 / 255.0, green: 224.0 / 255.0, blue: 224.0 / 255.0, alpha: 1.0) // #E0E0E0
    static let rowSeparator        = UIColor(red: 218.0 / 255.0, green: 218.0 / 255.0, blue: 218.0 / 255.0, alpha: 1.0) // #DADADA
    static let readerDivider       = UIColor(red: 150.0 / 255.0, green: 150.0 / 255.0, blue: 150.0 / 255.0, alpha: 1.0) // #969696

    static let buttonFill          = UIColor(red: 214.0 / 255.0, green: 214.0 / 255.0, blue: 214.0 / 255.0, alpha: 1.0) // #D6D6D6
    static let buttonHighlighted   = UIColor(red: 192.0 / 255.0, green: 192.0 / 255.0, blue: 192.0 / 255.0, alpha: 1.0) // #C0C0C0
    static let buttonTopHighlight  = UIColor(red: 228.0 / 255.0, green: 228.0 / 255.0, blue: 228.0 / 255.0, alpha: 1.0) // #E4E4E4
    static let buttonBorder        = UIColor(red: 186.0 / 255.0, green: 186.0 / 255.0, blue: 186.0 / 255.0, alpha: 1.0) // #BABABA
    static let buttonBottomShadow  = UIColor(red: 156.0 / 255.0, green: 156.0 / 255.0, blue: 156.0 / 255.0, alpha: 1.0) // #9C9C9C

    static let primaryText         = UIColor(red: 26.0 / 255.0,  green: 26.0 / 255.0,  blue: 26.0 / 255.0,  alpha: 1.0) // #1A1A1A
    static let secondaryText       = UIColor(red: 92.0 / 255.0,  green: 92.0 / 255.0,  blue: 92.0 / 255.0,  alpha: 1.0) // #5C5C5C
    static let echoTagMaroon       = UIColor(red: 96.0 / 255.0,  green: 28.0 / 255.0,  blue: 28.0 / 255.0,  alpha: 1.0) // #601C1C
    static let accentBlue          = UIColor(red: 24.0 / 255.0,  green: 102.0 / 255.0, blue: 194.0 / 255.0, alpha: 1.0) // #1866C2
    static let unreadDot           = UIColor(red: 24.0 / 255.0,  green: 102.0 / 255.0, blue: 194.0 / 255.0, alpha: 1.0)
    static let quoteText           = UIColor(red: 40.0 / 255.0,  green: 90.0 / 255.0,  blue: 105.0 / 255.0, alpha: 1.0)
    static let fieldBackground     = UIColor.white
    static let fieldBorder         = UIColor(red: 198.0 / 255.0, green: 198.0 / 255.0, blue: 198.0 / 255.0, alpha: 1.0)

    // MARK: - Navigation Bar Appearance

    static func applyNavigationBarStyle(to navBar: UINavigationBar) {
        navBar.isTranslucent = false
        navBar.tintColor = actionBarIconTint
        navBar.barTintColor = actionBarBackground

        if #available(iOS 13.0, *) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = actionBarBackground
            appearance.shadowColor = actionBarBorder
            appearance.titleTextAttributes = [
                .foregroundColor: primaryText,
                .font: UIFont.systemFont(ofSize: 18, weight: .regular)
            ]
            navBar.standardAppearance = appearance
            navBar.scrollEdgeAppearance = appearance
            navBar.compactAppearance = appearance
            if #available(iOS 15.0, *) {
                navBar.compactScrollEdgeAppearance = appearance
            }
        } else {
            navBar.titleTextAttributes = [
                .foregroundColor: primaryText,
                .font: UIFont.systemFont(ofSize: 18, weight: .regular)
            ]
            navBar.shadowImage = solidImage(color: actionBarBorder, size: CGSize(width: 1, height: 1))
            navBar.setBackgroundImage(solidImage(color: actionBarBackground, size: CGSize(width: 1, height: 1)), for: .default)
        }
    }

    /// Configures a pushed or root view controller's navigation bar with the Android AfterShock
    /// left-aligned `[<] [AppIcon] Title` header.
    @discardableResult
    static func configureActionBar(
        for viewController: UIViewController,
        title: String,
        showBack: Bool,
        backTarget: Any? = nil,
        backAction: Selector? = nil
    ) -> AfterShockActionBarHeader {
        if #available(iOS 13.0, *) {
            viewController.overrideUserInterfaceStyle = .light
        }
        viewController.navigationItem.title = ""
        viewController.navigationItem.hidesBackButton = showBack

        let header = AfterShockActionBarHeader(title: title, showBack: showBack)
        if showBack {
            if let target = backTarget, let action = backAction {
                header.addTarget(target, action: action, for: .touchUpInside)
            } else {
                header.onTap = { [weak viewController] in
                    viewController?.navigationController?.popViewController(animated: true)
                }
            }
        }
        viewController.navigationItem.leftBarButtonItem = UIBarButtonItem(customView: header)
        return header
    }

    static func solidImage(color: UIColor, size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - Date & Attribute Formatting

    private static let shortHeaderDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd MMM yy  HH:mm"
        return formatter
    }()

    static func formatHeaderDate(_ date: Date) -> String {
        return shortHeaderDateFormatter.string(from: date)
    }

    static func formatAttributes(_ raw: UInt16) -> String {
        let attrs = FidoMessageAttributes(rawValue: raw)
        var parts: [String] = []
        if attrs.contains(.private)    { parts.append("Pvt") }
        if attrs.contains(.crash)      { parts.append("Crsh") }
        if attrs.contains(.received)   { parts.append("Rcv") }
        if attrs.contains(.sent)       { parts.append("Snt") }
        if attrs.contains(.fileAttach) { parts.append("F/A") }
        if attrs.contains(.inTransit)  { parts.append("Trs") }
        if attrs.contains(.orphan)     { parts.append("Orp") }
        if attrs.contains(.killSent)   { parts.append("K/S") }
        if attrs.contains(.local)      { parts.append("Loc") }
        if attrs.contains(.hold)       { parts.append("Hld") }
        if attrs.contains(.fileRequest) { parts.append("FRQ") }
        if attrs.contains(.returnReceiptRequest) { parts.append("RRQ") }
        if attrs.contains(.isReturnReceipt) { parts.append("RRC") }
        if attrs.contains(.auditRequest) { parts.append("ARQ") }
        if attrs.contains(.fileUpdate) { parts.append("URQ") }
        return parts.joined(separator: " ")
    }
}

// MARK: - Navigation Controller with Light Status Bar & Edge-Swipe Back Support

final class AfterShockNavigationController: UINavigationController, UIGestureRecognizerDelegate {

    override var preferredStatusBarStyle: UIStatusBarStyle {
        if #available(iOS 13.0, *) {
            return .darkContent
        }
        return .default
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 13.0, *) {
            overrideUserInterfaceStyle = .light
        }
        AfterShockTheme.applyNavigationBarStyle(to: navigationBar)
        interactivePopGestureRecognizer?.delegate = self
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return viewControllers.count > 1
    }
}

// MARK: - Android Holo ActionBar Brand Header (`< [Icon] Title`)

final class AfterShockActionBarHeader: UIControl {

    var onTap: (() -> Void)?

    private let titleLabel = UILabel()

    init(title: String, showBack: Bool) {
        super.init(frame: .zero)

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = showBack ? 5 : 8
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false

        if showBack {
            let chevron = UIImageView(image: AfterShockIcons.backChevronIcon())
            chevron.contentMode = .scaleAspectFit
            chevron.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                chevron.widthAnchor.constraint(equalToConstant: 10),
                chevron.heightAnchor.constraint(equalToConstant: 18)
            ])
            stack.addArrangedSubview(chevron)
        }

        let iconView = UIImageView(image: AfterShockIcons.brandEnvelopeIcon(size: 28))
        iconView.contentMode = .scaleAspectFit
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 28),
            iconView.heightAnchor.constraint(equalToConstant: 28)
        ])
        stack.addArrangedSubview(iconView)

        titleLabel.text = title
        titleLabel.font = UIFont.systemFont(ofSize: 19, weight: .regular)
        titleLabel.textColor = AfterShockTheme.primaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(titleLabel)

        addSubview(stack)
        let maxHeaderWidth: CGFloat = showBack ? 185.0 : 220.0
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: 36),
            widthAnchor.constraint(lessThanOrEqualToConstant: maxHeaderWidth)
        ])

        isUserInteractionEnabled = showBack
        if showBack {
            addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateTitle(_ title: String) {
        titleLabel.text = title
    }

    override var isHighlighted: Bool {
        didSet {
            alpha = isHighlighted ? 0.55 : 1.0
        }
    }

    @objc private func handleTap() {
        onTap?()
    }
}

// MARK: - Authentic Android Holo Light Button

final class HoloButton: UIButton {

    private let topHighlightLayer = CALayer()
    private let bottomShadowLayer = CALayer()
    private let unreadBadgeLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .gray)

    var unreadCount: Int = 0 {
        didSet {
            if unreadCount > 0 {
                unreadBadgeLabel.isHidden = false
                let text = unreadCount > 99 ? "99+" : "\(unreadCount)"
                unreadBadgeLabel.text = " \(text) "
            } else {
                unreadBadgeLabel.isHidden = true
                unreadBadgeLabel.text = nil
            }
        }
    }

    var isBusy: Bool = false {
        didSet {
            if isBusy {
                spinner.startAnimating()
            } else {
                spinner.stopAnimating()
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        commonInit()
    }

    convenience init(title: String) {
        self.init(frame: .zero)
        setTitle(title, for: .normal)
    }

    private func commonInit() {
        backgroundColor = AfterShockTheme.buttonFill
        setTitleColor(AfterShockTheme.primaryText, for: .normal)
        setTitleColor(AfterShockTheme.secondaryText, for: .disabled)
        titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .regular)
        layer.cornerRadius = 2.0
        layer.borderWidth = 0.5
        layer.borderColor = AfterShockTheme.buttonBorder.cgColor
        clipsToBounds = true

        topHighlightLayer.backgroundColor = AfterShockTheme.buttonTopHighlight.cgColor
        layer.addSublayer(topHighlightLayer)

        bottomShadowLayer.backgroundColor = AfterShockTheme.buttonBottomShadow.cgColor
        layer.addSublayer(bottomShadowLayer)

        unreadBadgeLabel.isHidden = true
        unreadBadgeLabel.backgroundColor = AfterShockTheme.accentBlue
        unreadBadgeLabel.textColor = .white
        unreadBadgeLabel.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        unreadBadgeLabel.textAlignment = .center
        unreadBadgeLabel.layer.cornerRadius = 9
        unreadBadgeLabel.clipsToBounds = true
        unreadBadgeLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(unreadBadgeLabel)

        if #available(iOS 13.0, *) {
            spinner.style = .medium
        }
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)

        NSLayoutConstraint.activate([
            unreadBadgeLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            unreadBadgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            unreadBadgeLabel.heightAnchor.constraint(equalToConstant: 18),
            unreadBadgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),

            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
            spinner.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        topHighlightLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.0)
        bottomShadowLayer.frame = CGRect(x: 0, y: bounds.height - 2.0, width: bounds.width, height: 2.0)
    }

    override var isHighlighted: Bool {
        didSet {
            backgroundColor = isHighlighted ? AfterShockTheme.buttonHighlighted : AfterShockTheme.buttonFill
        }
    }

    override var isEnabled: Bool {
        didSet {
            alpha = isEnabled ? 1.0 : 0.7
        }
    }
}

// MARK: - Crisp Vector-Drawn Android Holo Icons

enum AfterShockIcons {

    /// Draws the iconic AfterShock blue rounded-square envelope app icon for the ActionBar.
    static func brandEnvelopeIcon(size: CGFloat = 28) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let rect = CGRect(x: 0.5, y: 0.5, width: size - 1, height: size - 1)
            let outerRadius = size * 0.21
            let outerPath = UIBezierPath(roundedRect: rect, cornerRadius: outerRadius)

            // Outer light-gray bezel + thin dark border
            UIColor(red: 214.0 / 255.0, green: 214.0 / 255.0, blue: 214.0 / 255.0, alpha: 1.0).setFill()
            outerPath.fill()
            UIColor(white: 0.28, alpha: 1.0).setStroke()
            outerPath.lineWidth = 0.8
            outerPath.stroke()

            // Inner royal-blue gradient rounded square
            let inset = size * 0.09
            let innerRect = rect.insetBy(dx: inset, dy: inset)
            let innerPath = UIBezierPath(roundedRect: innerRect, cornerRadius: size * 0.14)
            ctx.cgContext.saveGState()
            innerPath.addClip()
            let colors = [
                UIColor(red: 33.0 / 255.0, green: 130.0 / 255.0, blue: 235.0 / 255.0, alpha: 1.0).cgColor,
                UIColor(red: 16.0 / 255.0, green: 85.0 / 255.0,  blue: 176.0 / 255.0, alpha: 1.0).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
                ctx.cgContext.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: innerRect.midX, y: innerRect.minY),
                    end: CGPoint(x: innerRect.midX, y: innerRect.maxY),
                    options: []
                )
            }
            ctx.cgContext.restoreGState()
            UIColor(white: 0.15, alpha: 0.85).setStroke()
            innerPath.lineWidth = 0.7
            innerPath.stroke()

            // Centered light-gray envelope with black outlines
            let envW = innerRect.width * 0.74
            let envH = innerRect.height * 0.52
            let envRect = CGRect(
                x: innerRect.midX - envW / 2.0,
                y: innerRect.midY - envH / 2.0,
                width: envW,
                height: envH
            )
            let envPath = UIBezierPath(roundedRect: envRect, cornerRadius: 1.0)
            UIColor(white: 0.87, alpha: 1.0).setFill()
            envPath.fill()

            let strokeColor = UIColor(white: 0.1, alpha: 1.0)
            strokeColor.setStroke()
            let lw = max(1.0, size * 0.045)
            envPath.lineWidth = lw
            envPath.stroke()

            // Bottom fold lines
            let bottomFold = UIBezierPath()
            bottomFold.move(to: CGPoint(x: envRect.minX + 0.5, y: envRect.maxY - 0.5))
            bottomFold.addLine(to: CGPoint(x: envRect.midX - envW * 0.12, y: envRect.midY + envH * 0.04))
            bottomFold.move(to: CGPoint(x: envRect.maxX - 0.5, y: envRect.maxY - 0.5))
            bottomFold.addLine(to: CGPoint(x: envRect.midX + envW * 0.12, y: envRect.midY + envH * 0.04))
            bottomFold.lineWidth = lw * 0.85
            bottomFold.stroke()

            // Top V flap
            let flap = UIBezierPath()
            flap.move(to: CGPoint(x: envRect.minX + 0.5, y: envRect.minY + 0.5))
            flap.addLine(to: CGPoint(x: envRect.midX, y: envRect.midY + envH * 0.14))
            flap.addLine(to: CGPoint(x: envRect.maxX - 0.5, y: envRect.minY + 0.5))
            flap.lineWidth = lw
            flap.lineJoinStyle = .round
            flap.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    /// Sleek Android Holo `<` up-navigation caret.
    static func backChevronIcon() -> UIImage {
        let size = CGSize(width: 10, height: 18)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 8.0, y: 2.0))
            path.addLine(to: CGPoint(x: 2.0, y: 9.0))
            path.addLine(to: CGPoint(x: 8.0, y: 16.0))
            UIColor(white: 0.52, alpha: 1.0).setStroke()
            path.lineWidth = 2.0
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    /// Three horizontal sliders/equalizer icon matching AfterShock Android's Settings icon.
    static func settingsSlidersIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor.black.setFill()
            UIColor.black.setStroke()

            let ys: [CGFloat] = [6.0, 12.0, 18.0]
            let knobXs: [CGFloat] = [15.5, 8.5, 16.5]
            for (y, kx) in zip(ys, knobXs) {
                let line = UIBezierPath()
                line.move(to: CGPoint(x: 2.5, y: y))
                line.addLine(to: CGPoint(x: 21.5, y: y))
                line.lineWidth = 2.0
                line.lineCapStyle = .butt
                line.stroke()

                let knob = UIBezierPath(roundedRect: CGRect(x: kx - 1.8, y: y - 3.2, width: 3.6, height: 6.4), cornerRadius: 1.0)
                knob.fill()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Vertical 3-dot Android overflow menu icon (`⋮`).
    static func overflowMenuIcon() -> UIImage {
        let size = CGSize(width: 20, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor.black.setFill()
            let dotSize: CGFloat = 3.6
            for y in [5.5, 12.0, 18.5] as [CGFloat] {
                let rect = CGRect(x: (size.width - dotSize) / 2.0, y: y - dotSize / 2.0, width: dotSize, height: dotSize)
                UIBezierPath(ovalIn: rect).fill()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Curved left-pointing Holo Reply arrow (matching Play Store screenshot 3 icon #1).
    static func replyIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 10.0, y: 9.0))
            path.addLine(to: CGPoint(x: 10.0, y: 5.0))
            path.addLine(to: CGPoint(x: 3.0, y: 12.0))
            path.addLine(to: CGPoint(x: 10.0, y: 19.0))
            path.addLine(to: CGPoint(x: 10.0, y: 14.8))
            path.addCurve(
                to: CGPoint(x: 21.0, y: 19.5),
                controlPoint1: CGPoint(x: 15.0, y: 14.8),
                controlPoint2: CGPoint(x: 18.8, y: 16.2)
            )
            path.addCurve(
                to: CGPoint(x: 10.0, y: 9.0),
                controlPoint1: CGPoint(x: 19.8, y: 12.8),
                controlPoint2: CGPoint(x: 16.0, y: 9.0)
            )
            path.close()
            UIColor.black.setFill()
            path.fill()
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Right-pointing Holo Forward / Reply-other arrow with trailing lines (matching screenshot 3 icon #2).
    static func forwardIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor.black.setFill()

            // Arrow head + shaft on right
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: 13.5, y: 5.5))
            arrow.addLine(to: CGPoint(x: 21.5, y: 12.0))
            arrow.addLine(to: CGPoint(x: 13.5, y: 18.5))
            arrow.addLine(to: CGPoint(x: 13.5, y: 14.5))
            arrow.addLine(to: CGPoint(x: 9.5, y: 14.5))
            arrow.addLine(to: CGPoint(x: 9.5, y: 9.5))
            arrow.addLine(to: CGPoint(x: 13.5, y: 9.5))
            arrow.close()
            arrow.fill()

            // Trailing motion/quote slanted stripes on left
            for x in [2.5, 5.8] as [CGFloat] {
                let stripe = UIBezierPath()
                stripe.move(to: CGPoint(x: x + 1.2, y: 9.5))
                stripe.addLine(to: CGPoint(x: x + 3.2, y: 9.5))
                stripe.addLine(to: CGPoint(x: x + 2.0, y: 14.5))
                stripe.addLine(to: CGPoint(x: x, y: 14.5))
                stripe.close()
                stripe.fill()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Three-node connected Holo Share icon (matching screenshot 3 icon #3).
    static func shareIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let pLeft = CGPoint(x: 6.0, y: 12.0)
            let pTop = CGPoint(x: 17.5, y: 5.5)
            let pBottom = CGPoint(x: 17.5, y: 18.5)

            let lines = UIBezierPath()
            lines.move(to: pTop)
            lines.addLine(to: pLeft)
            lines.addLine(to: pBottom)
            UIColor.black.setStroke()
            lines.lineWidth = 2.0
            lines.stroke()

            UIColor.black.setFill()
            let r: CGFloat = 3.0
            for pt in [pLeft, pTop, pBottom] {
                UIBezierPath(ovalIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)).fill()
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Clean Holo Compose / New Message icon.
    static func composeIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            UIColor.black.setStroke()
            UIColor.black.setFill()

            // Envelope / page box
            let box = UIBezierPath()
            box.move(to: CGPoint(x: 13.0, y: 4.5))
            box.addLine(to: CGPoint(x: 4.5, y: 4.5))
            box.addLine(to: CGPoint(x: 4.5, y: 19.5))
            box.addLine(to: CGPoint(x: 19.5, y: 19.5))
            box.addLine(to: CGPoint(x: 19.5, y: 11.0))
            box.lineWidth = 2.0
            box.lineJoinStyle = .round
            box.lineCapStyle = .round
            box.stroke()

            // Diagonal pencil
            let pencil = UIBezierPath()
            pencil.move(to: CGPoint(x: 10.5, y: 13.5))
            pencil.addLine(to: CGPoint(x: 18.8, y: 5.2))
            pencil.lineWidth = 2.4
            pencil.lineCapStyle = .round
            pencil.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Crisp Holo `+` add icon.
    static func addIcon() -> UIImage {
        let size = CGSize(width: 24, height: 24)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 12.0, y: 4.5))
            path.addLine(to: CGPoint(x: 12.0, y: 19.5))
            path.move(to: CGPoint(x: 4.5, y: 12.0))
            path.addLine(to: CGPoint(x: 19.5, y: 12.0))
            UIColor.black.setStroke()
            path.lineWidth = 2.2
            path.lineCapStyle = .square
            path.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }
}
