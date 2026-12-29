//
//  ConsoleLine.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 20/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation
import UIKit

class ConsoleLine: UITableViewCell {

    static let reuseIdentifier = "ConsoleLine"

    private let messageLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        setupViews()
    }

    private func setupViews() {
        selectionStyle = .none
        backgroundColor = AfterShockTheme.screenBackground
        contentView.backgroundColor = AfterShockTheme.screenBackground

        messageLabel.font = AfterShockTheme.consoleFont()
        messageLabel.textColor = AfterShockTheme.primaryText
        messageLabel.numberOfLines = 0
        messageLabel.lineBreakMode = .byWordWrapping
        messageLabel.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(messageLabel)
        NSLayoutConstraint.activate([
            messageLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 1.5),
            messageLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -1.5),
            messageLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            messageLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10)
        ])
    }

    func setText(text: String, fontSize: CGFloat = AfterShockTheme.configuredFontSize) {
        messageLabel.font = AfterShockTheme.consoleFont(size: fontSize)
        messageLabel.text = text
    }
}
