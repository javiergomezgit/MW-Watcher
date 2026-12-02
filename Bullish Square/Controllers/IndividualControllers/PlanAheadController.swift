//
//  PlanAheadController.swift
//  Bullish Square
//
//  Created by Javier Gomez on 12/2/26.
//

import UIKit

///"Why decide in advance?" (BS-334), behind the short-term plan's target, floor and deadline.
///It explains why numbers chosen calmly help, with no claim of catching the best moment and no
///research figures: the app has none for this.
final class PlanAheadController: UIViewController {

    private static let paragraphs: [(title: String?, body: String)] = [
        (nil, "A plan written before the price moves is easier to keep than a decision made while it moves."),
        ("Why decide now",
         "When a stock jumps or falls, it is hard to remember why you were watching it. Writing down a target, "
            + "a floor and a date now means those numbers were picked calmly, by you."),
        ("What the app does",
         "After each close it checks your numbers. When one is reached, or the date comes first, it tells you "
            + "and asks whether your reason for watching is still true. What you do next is up to you."),
        ("What this is not",
         "Not a way to catch the best price, and not advice. The app never suggests the numbers and never "
            + "sells anything.")
    ]

    func embedded() -> UINavigationController {
        let navigation = UINavigationController(rootViewController: self)
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Why Decide in Advance?"
        view.backgroundColor = UIColor(named: "colorPrimary")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -20)
        ])

        for paragraph in Self.paragraphs {
            if let title = paragraph.title {
                let heading = UILabel()
                heading.text = title
                heading.font = UIFont.preferredFont(forTextStyle: .headline)
                heading.adjustsFontForContentSizeCategory = true
                heading.accessibilityTraits = .header
                heading.numberOfLines = 0
                stack.addArrangedSubview(heading)
                stack.setCustomSpacing(4, after: heading)
            }
            let body = UILabel()
            body.text = paragraph.body
            body.font = UIFont.preferredFont(forTextStyle: .body)
            body.adjustsFontForContentSizeCategory = true
            body.textColor = paragraph.title == "What this is not" ? .secondaryLabel : .label
            body.numberOfLines = 0
            stack.addArrangedSubview(body)
        }
    }
}
