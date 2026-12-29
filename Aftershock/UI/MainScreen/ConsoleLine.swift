//
//  ConsoleCell.swift
//  Aftershock
//
//  Created by Anatoly Vdovichev on 20/04/2019.
//  Copyright © 2019 ASVCorp. All rights reserved.
//

import Foundation
import UIKit

class ConsoleLine: UITableViewCell {

    @IBOutlet weak var lineText: UILabel!

    override func awakeFromNib() {
        super.awakeFromNib()
        selectionStyle = .none
        lineText.font = UIFont(name: "Menlo-Regular", size: 12) ?? UIFont.systemFont(ofSize: 12)
        if #available(iOS 13.0, *) {
            backgroundColor = .systemBackground
            contentView.backgroundColor = .systemBackground
            lineText.textColor = .label
        }
    }

    func setText(text: String) {
        lineText.text = text
    }
}
