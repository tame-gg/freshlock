//
//  GracePeriodEditor.swift
//  FreshLock
//

import FreshLockCore
import SwiftUI

/// The binding owns the duration. Local state only tracks how the user is
/// editing it, so crossing a preset while stepping won't dismiss Custom.
struct GracePeriodEditor: View {
    @Binding var seconds: Int
    var radioStyle = false
    @State private var editingUnit: GracePeriodUnit?

    private enum Choice: Hashable {
        case immediate
        case preset(GracePeriodPreset)
        case custom
    }

    private var choice: Binding<Choice> {
        Binding(
            get: {
                if editingUnit != nil {
                    return .custom
                }
                if seconds == 0 {
                    return .immediate
                }
                return GracePeriodPreset.matching(seconds).map(Choice.preset) ?? .custom
            },
            set: { selection in
                switch selection {
                case .immediate:
                    editingUnit = nil
                    seconds = 0
                case let .preset(preset):
                    editingUnit = nil
                    seconds = preset.seconds
                case .custom:
                    editingUnit = unit
                }
            }
        )
    }

    private var unit: GracePeriodUnit {
        if let editingUnit, seconds.isMultiple(of: editingUnit.toSeconds(1)) {
            return editingUnit
        }
        return GracePeriodUnit.preferredDisplay(forSeconds: seconds).unit
    }

    private var quantity: Binding<Int> {
        Binding(
            get: { seconds / unit.toSeconds(1) },
            set: { value in
                let selected = unit
                editingUnit = selected
                seconds = selected.toSeconds(min(max(0, value), selected.maxValue))
            }
        )
    }

    private var selectedUnit: Binding<GracePeriodUnit> {
        Binding(
            get: { unit },
            set: { newUnit in
                // Change the unit of the entered quantity. Rounding e.g. 15
                // seconds down to zero minutes would silently disable grace.
                let amount = min(quantity.wrappedValue, newUnit.maxValue)
                editingUnit = newUnit
                seconds = newUnit.toSeconds(amount)
            }
        )
    }

    var body: some View {
        VStack(alignment: radioStyle ? .leading : .trailing, spacing: 10) {
            if radioStyle {
                picker.pickerStyle(.radioGroup)
            } else {
                picker.pickerStyle(.menu)
            }
            if choice.wrappedValue == .custom {
                HStack(spacing: 6) {
                    TextField("Duration", value: quantity, format: .number.grouping(.never))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 58)
                    Stepper("Duration", value: quantity, in: 0 ... unit.maxValue)
                        .labelsHidden()
                    Picker("Unit", selection: selectedUnit) {
                        ForEach(GracePeriodUnit.allCases, id: \.self) { unit in
                            Text(unit.displayName).tag(unit)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
    }

    private var picker: some View {
        Picker("Grace period after unlock", selection: choice) {
            Text("No delay").tag(Choice.immediate)
            ForEach(GracePeriodPreset.allCases, id: \.self) { preset in
                Text(preset.displayName).tag(Choice.preset(preset))
            }
            Text("Custom").tag(Choice.custom)
        }
        .labelsHidden()
        .fixedSize()
    }
}
