import PeopleFaceCore
import SwiftUI

/// Practice of names, with the people of one group or of all groups.
struct QuizView: View {
    let database: AppDatabase
    /// `nil` for all groups.
    let groupId: Int64?
    let groupName: String?

    var body: some View {
        // The quiz is made once. `QuizContent` keeps it from then on.
        ObservedContent(values: { once { try await database.quiz(groupId: groupId) } }) { quiz in
            if quiz.question == nil {
                MessageView(title: "Add photos to people to start practicing their names.", systemImage: "photo") {}
            } else {
                QuizContent(database: database, quiz: quiz)
            }
        }
        .navigationTitle("Quiz")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text("Quiz")
                        .font(.headline)
                    (groupName.map { Text($0) } ?? Text("All groups"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
    }
}

/// The result of `work`, as a sequence with one value.
private func once<Value: Sendable>(
    _ work: @escaping @Sendable () async throws -> Value
) -> AsyncThrowingStream<Value, any Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                continuation.yield(try await work())
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}

private struct QuizContent: View {
    private enum Focus { case picture, name }

    let database: AppDatabase
    @State var quiz: Quiz

    /// Where VoiceOver goes when the screen changes.
    @AccessibilityFocusState private var focus: Focus?
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        if let question = quiz.question {
            // The picture takes the room that is left, so there is nothing to scroll unless the text is very large.
            GeometryReader { geometry in
                ScrollView {
                    let isLow = verticalSizeClass == .compact
                    let layout = isLow
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(spacing: 12))
                    layout {
                        if !isLow { modePicker }
                        QuizPicture(database: database, photoId: question.photoId)
                            // Without this ideal height it would be as high as wide, and always scroll.
                            .frame(minHeight: 180, idealHeight: 180, maxHeight: max(180, geometry.size.height - 32))
                            .accessibilityFocused($focus, equals: .picture)
                        VStack(spacing: 12) {
                            if isLow { modePicker }
                            if quiz.isRevealed { name(question.person) }
                            if quiz.mode == .choices {
                                options(question)
                            } else {
                                flashcardButtons
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true) // Scrolls rather than cutting off text.
                    }
                    .padding()
                    .frame(maxWidth: isLow ? .infinity : 480, minHeight: geometry.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .toolbar {
                if quiz.total > 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text(verbatim: "\(quiz.correct) / \(quiz.total)")
                            .monospacedDigit()
                            .fixedSize()
                            .accessibilityLabel(Text("\(quiz.correct) right out of \(quiz.total)"))
                    }
                }
            }
        }
    }

    @ViewBuilder private var modePicker: some View {
        if quiz.canUseChoices {
            Picker("Quiz", selection: $quiz.mode) {
                Text("Multiple choice").tag(Quiz.Mode.choices)
                Text("Flashcard").tag(Quiz.Mode.flashcard)
            }
            .pickerStyle(.segmented)
        }
    }

    private func name(_ row: PersonRow) -> some View {
        VStack(spacing: 4) {
            Text(row.person.name)
                .font(.title.bold())
            Text(verbatim: joined(row.person.role.label, row.familyName, row.groupName))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityFocused($focus, equals: .name)
    }

    // MARK: Multiple choice

    @ViewBuilder private func options(_ question: Quiz.Question) -> some View {
        ForEach(question.options) { option in
            let result = result(of: option, question)
            Button { choose(option.id) } label: {
                Text(option.person.name)
            }
            .buttonStyle(OptionStyle(result: result))
            .disabled(quiz.answer != nil)
            .accessibilityValue(result.map { Text($0.label) } ?? Text(verbatim: ""))
        }
        // It has its place before it is shown. Otherwise it would appear under the finger that chose the last option.
        let isAnswered = quiz.answer != nil
        Button { ask { $0.next() } } label: { wide("Next") }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .opacity(isAnswered ? 1 : 0)
            .disabled(!isAnswered)
            .accessibilityHidden(!isAnswered)
    }

    /// Nothing to say about an option before the answer, and about the wrong ones that were not chosen.
    private func result(of option: PersonRow, _ question: Quiz.Question) -> AnswerResult? {
        guard let answer = quiz.answer else { return nil }
        if option.id == question.person.id { return .right }
        return option.id == answer ? .wrong : nil
    }

    private func choose(_ personId: Int64) {
        quiz.choose(personId)
        let result: AnswerResult = personId == quiz.question?.person.id ? .right : .wrong
        var announcement = AttributedString(localized: result.label)
        // Otherwise moving to the name would interrupt it.
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
        focus = .name
    }

    // MARK: Flashcards

    @ViewBuilder private var flashcardButtons: some View {
        if quiz.isRevealed {
            // One above the other when very large text leaves no room beside each other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { gradeButtons }
                VStack(spacing: 8) { gradeButtons }
            }
            .controlSize(.large)
        } else {
            Button {
                quiz.reveal()
                focus = .name
            } label: {
                wide("Show name")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    @ViewBuilder private var gradeButtons: some View {
        Button { ask { $0.grade(knewIt: false) } } label: { wide("I didn't know") }
            .buttonStyle(.bordered)
        Button { ask { $0.grade(knewIt: true) } } label: { wide("I knew it") }
            .buttonStyle(.borderedProminent)
    }

    private func wide(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(maxWidth: .infinity)
    }

    /// Goes on to the next question.
    private func ask(_ change: (inout Quiz) -> Void) {
        change(&quiz)
        focus = .picture
    }
}

private enum AnswerResult {
    case right, wrong

    var label: LocalizedStringResource {
        switch self {
        case .right: "Right answer"
        case .wrong: "Wrong answer"
        }
    }

    var systemImage: String {
        switch self {
        case .right: "checkmark.circle.fill"
        case .wrong: "xmark.circle.fill"
        }
    }

    /// The colors of the Android app. White text is easy to read on both.
    var color: Color {
        switch self {
        case .right: Color(red: 0x2E / 255, green: 0x7D / 255, blue: 0x32 / 255)
        case .wrong: Color(red: 0xC6 / 255, green: 0x28 / 255, blue: 0x28 / 255)
        }
    }
}

/// One of the names to choose from. After the answer, a symbol says the same as the color.
private struct OptionStyle: ButtonStyle {
    let result: AnswerResult?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .overlay(alignment: .leading) {
                if let result { Image(systemName: result.systemImage) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .foregroundStyle(result == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .background(result?.color ?? Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The photo to recognize, as large as fits. Until it is loaded, the place is empty: another person's photo must never
/// be shown with this question.
private struct QuizPicture: View {
    let database: AppDatabase
    let photoId: Int64
    @State private var loaded: (photoId: Int64, image: UIImage)?

    var body: some View {
        Color(.systemGray5)
            .overlay {
                if let loaded, loaded.photoId == photoId {
                    Image(uiImage: loaded.image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement()
            .accessibilityLabel(Text("Who is this?")) // Not the name, as that is the answer.
            .accessibilityAddTraits(.isImage)
            .task(id: photoId) {
                guard let data = try? await database.photoImage(photoId),
                    let image = await UIImage(data: data)?.byPreparingForDisplay(), !Task.isCancelled
                else { return }
                loaded = (photoId, image)
            }
    }
}
