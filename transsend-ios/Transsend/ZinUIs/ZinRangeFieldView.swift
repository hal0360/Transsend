//
//  ZinRangeFieldView.swift
//  Transsend iOS
//
//  Created on 18/08/25.
//

import SwiftUI

/// A range, as Android's `rangeFieldView` lays it out (AMSUIRangeField.kt:
/// 34-70): one row, its value as a whole number and then the bar across the
/// rest of it, with no min or max labels. Read-only, only the value.
struct ZinRangeFieldView: View {

    @Bindable var rangeField: AMSRangeField
    /// Whether it takes input here (`isEditable`, AMSUIRangeField.kt:52).
    var editable: Bool = true

    var body: some View {

        HStack(spacing: getValueSpacing()) {
            Text(rangeField.displayValue)
                .monospacedDigit()
            // A Slider over lower > upper traps, and a template can send one
            // (min above max, or only a min with max at its default 0).
            // Android's SeekBar clamps bad bounds and goes inert
            // (AMSUIRangeField.kt:52-61), and a single point has nothing to
            // slide either, so both show only the value.
            if editable && rangeField.hasSlidableRange {
                Slider(
                    value: boundedValue,
                    in: Float(rangeField.minValue)...Float(rangeField.maxValue),
                    step: 1
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)

    }

    /// The value clamped into the Slider's bounds. Only reading clamps: a
    /// stored value outside them isn't rewritten, and no JS fires, just
    /// because the field was drawn. Dragging writes the whole number the
    /// Slider is at; the value itself stays an Int32, so the Float lives
    /// only here.
    private var boundedValue: Binding<Float> {
        Binding(
            get: {
                Float(min(max(Int(rangeField.setValue), rangeField.minValue), rangeField.maxValue))
            },
            set: { rangeField.setValue = rangeField.value(fromSlider: $0) }
        )
    }

    /// Gap between the value and the bar (the SeekBar's 15px margin,
    /// AMSUIRangeField.kt:63).
    private func getValueSpacing() -> CGFloat {
        if #available(iOS 26.0, *) {
            return 10
        } else {
            return 12
        }
    }
}
