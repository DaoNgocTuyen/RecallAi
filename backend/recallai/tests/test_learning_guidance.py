from dataclasses import replace

import pytest

from app.features.learning_guidance import (
    AggregateEvidence,
    ChapterEvidence,
    ItemEvidence,
    OutcomeCounts,
    build_guidance,
)


def _chapter(chapter_id: str, correct: int, wrong: int, blank: int) -> ChapterEvidence:
    return ChapterEvidence(
        chapter_id, f"Chương {chapter_id}", OutcomeCounts(correct, wrong, blank)
    )


def _item(
    item_id: str, position: int, chapter_id: str, correct: int, wrong: int, blank: int
) -> ItemEvidence:
    return ItemEvidence(
        item_id, position, chapter_id, OutcomeCounts(correct, wrong, blank)
    )


@pytest.mark.parametrize("role", ["student", "teacher"])
def test_no_graded_evidence_does_not_make_recommendations(role):
    evidence = AggregateEvidence(role, chapters=(_chapter("a", 0, 0, 0),))
    guidance = build_guidance(evidence)

    assert guidance.enough_data is False
    assert guidance.suggested_item_ids == ()
    assert guidance.chapters[0].accuracy is None
    assert guidance.chapters[0].study_action is None
    assert guidance.chapters[0].reason.startswith("Chưa có lượt chấm")


def test_student_chapter_threshold_sample_and_exact_accuracy():
    evidence = AggregateEvidence(
        "student",
        chapters=(
            _chapter("small", 0, 1, 1),
            _chapter("border", 3, 1, 1),
            _chapter("review", 1, 1, 1),
        ),
    )
    guidance = build_guidance(evidence)
    small, review, border = guidance.chapters

    assert guidance.enough_data is True
    assert guidance.suggested_item_ids == ()
    assert (
        small.chapter_id,
        small.enough_data,
        small.needs_review,
        small.accuracy,
    ) == ("small", False, False, None)
    assert small.study_action is None
    assert (review.chapter_id, review.opportunity_count, review.accuracy) == (
        "review",
        3,
        33.33,
    )
    assert review.needs_review is True
    assert review.suggested_item_ids == ()
    assert review.reason == "Đúng 1/3 lượt chấm; sai 1, bỏ trống 1."
    assert review.study_action
    assert (
        border.chapter_id,
        border.enough_data,
        border.needs_review,
        border.accuracy,
    ) == ("border", True, False, 60.0)


@pytest.mark.parametrize(
    ("correct", "wrong", "blank", "expected_accuracy", "needs_review"),
    [
        (0, 0, 3, 0.0, True),
        (3, 0, 0, 100.0, False),
        (1, 31, 0, 3.13, True),  # 3.125% rounds half-up
        (
            59_999,
            1,
            40_000,
            60.0,
            True,
        ),  # classification is not based on a display roundoff
    ],
)
def test_student_percent_rounding_does_not_change_threshold(
    correct, wrong, blank, expected_accuracy, needs_review
):
    evidence = AggregateEvidence(
        "student", chapters=(_chapter("a", correct, wrong, blank),)
    )
    (result,) = build_guidance(evidence).chapters

    assert result.accuracy == expected_accuracy
    assert result.needs_review is needs_review


def test_review_action_distinguishes_blank_heavy_and_wrong_heavy_results():
    guidance = build_guidance(
        AggregateEvidence(
            "student",
            chapters=(_chapter("blanks", 0, 0, 3), _chapter("wrong", 0, 3, 0)),
        )
    )
    blanks, wrong = guidance.chapters

    assert blanks.study_action != wrong.study_action
    assert (blanks.wrong_count, blanks.unanswered_count) == (0, 3)
    assert (wrong.wrong_count, wrong.unanswered_count) == (3, 0)


def test_teacher_recommendations_are_grouped_by_topic_and_deterministic():
    evidence = AggregateEvidence(
        "teacher",
        chapters=(
            _chapter("z", 1, 1, 2),
            _chapter("b", 2, 0, 2),
            _chapter("a", 1, 3, 2),
            _chapter("c", 4, 0, 0),
        ),
        items=(
            _item("b20", 20, "b", 2, 0, 0),
            _item("a3", 3, "a", 1, 0, 1),
            _item("a2", 2, "a", 0, 1, 1),
            _item("z6", 6, "z", 1, 1, 0),
            _item("a1", 1, "a", 0, 2, 0),
            _item("z4", 4, "z", 0, 0, 2),
            _item("b21", 21, "b", 0, 0, 2),
        ),
        recipient_count=9,
        submitted_count=2,
    )
    guidance = build_guidance(evidence)

    assert guidance == build_guidance(
        replace(evidence, chapters=evidence.chapters[::-1], items=evidence.items[::-1])
    )
    assert guidance.enough_data
    assert [c.chapter_id for c in guidance.chapters] == ["a", "z", "b", "c"]
    assert [c.suggested_item_ids for c in guidance.chapters] == [
        ("a1", "a2", "a3"),
        ("z4", "z6"),
        ("b21",),
        (),
    ]
    assert guidance.suggested_item_ids == ("a1", "a2", "a3", "z4", "z6", "b21")

    a = guidance.chapters[0]
    assert (
        a.correct_count,
        a.wrong_count,
        a.unanswered_count,
        a.opportunity_count,
    ) == (1, 3, 2, 6)
    assert a.reason == "Đúng 1/6 lượt chấm; sai 3, bỏ trống 2."


def test_teacher_tie_uses_chapter_identity_then_question_position():
    evidence = AggregateEvidence(
        "teacher",
        chapters=(_chapter("z", 0, 2, 2), _chapter("a", 0, 2, 2)),
        items=(
            _item("z-first", 1, "z", 0, 2, 0),
            _item("a-last", 4, "a", 0, 0, 2),
            _item("a-first", 2, "a", 0, 2, 0),
            _item("z-last", 3, "z", 0, 0, 2),
        ),
        recipient_count=5,
        submitted_count=2,
    )

    assert build_guidance(evidence).suggested_item_ids == (
        "a-first",
        "a-last",
        "z-first",
        "z-last",
    )


def test_teacher_review_only_returns_supplied_eligible_ids_under_threshold():
    evidence = AggregateEvidence(
        "teacher",
        chapters=(_chapter("a", 4, 4, 8),),
        items=(
            _item("hit", 1, "a", 4, 0, 0),
            _item("review", 3, "a", 0, 0, 4),
        ),
        recipient_count=30,
        submitted_count=4,
    )

    assert build_guidance(evidence).suggested_item_ids == ("review",)


def test_teacher_one_submission_keeps_evidence_but_omits_guidance():
    evidence = AggregateEvidence(
        "teacher",
        chapters=(_chapter("a", 0, 4, 0),),
        items=(_item("a1", 1, "a", 0, 1, 0),),
        recipient_count=22,
        submitted_count=1,
    )
    guidance = build_guidance(evidence)
    (a,) = guidance.chapters

    assert guidance.enough_data is False
    assert guidance.suggested_item_ids == ()
    assert (a.opportunity_count, a.wrong_count) == (4, 4)
    assert "ít nhất 2 bài nộp" in a.reason


def test_no_review_for_teacher_chapter_with_fewer_than_three_opportunities():
    evidence = AggregateEvidence(
        "teacher",
        chapters=(_chapter("a", 0, 2, 0),),
        items=(_item("a1", 1, "a", 0, 2, 0),),
        recipient_count=3,
        submitted_count=2,
    )

    assert build_guidance(evidence).enough_data is False
    assert build_guidance(evidence).suggested_item_ids == ()


@pytest.mark.parametrize("bad", [-1, True, 0.5])
def test_counts_reject_negative_or_non_integer_values(bad):
    with pytest.raises(ValueError, match="wrong_count"):
        OutcomeCounts(0, bad, 0)


@pytest.mark.parametrize(
    "evidence",
    [
        AggregateEvidence("student", items=(_item("a1", 1, "a", 0, 2, 0),)),
        AggregateEvidence("student", recipient_count=1, submitted_count=1),
    ],
)
def test_student_evidence_rejects_teacher_item_or_roster_data(evidence):
    with pytest.raises(ValueError, match="only published chapter aggregates"):
        build_guidance(evidence)


@pytest.mark.parametrize(
    ("changes", "match"),
    [
        ({"role": "other"}, "role must"),
        ({"submitted_count": 4}, "cannot exceed"),
        ({"submitted_count": 0}, "requires submitted attempts"),
        ({"chapters": (_chapter("a", 0, 1, 2),)}, "keyed items times submissions"),
        (
            {"chapters": (_chapter("a", 0, 2, 2), _chapter("a", 0, 2, 2))},
            "duplicate chapter",
        ),
        ({"items": (_item("a1", 1, "x", 0, 2, 0),)}, "no matching chapter"),
        ({"items": (_item("a1", 1, "a", 0, 1, 0),)}, "outcome for every submission"),
        ({"items": (_item("a1", 1, "a", 2, 0, 0),)}, "contradict"),
        (
            {"items": (_item("a1", 1, "a", 0, 2, 0), _item("a1", 2, "a", 0, 0, 2))},
            "duplicate",
        ),
        (
            {"items": (_item("a1", 1, "a", 0, 2, 0), _item("a2", 1, "a", 0, 0, 2))},
            "duplicate",
        ),
    ],
)
def test_teacher_guidance_rejects_inconsistent_aggregates(changes, match):
    evidence = AggregateEvidence(
        "teacher",
        chapters=(_chapter("a", 0, 2, 2),),
        items=(_item("a1", 1, "a", 0, 2, 0),),
        recipient_count=3,
        submitted_count=2,
    )

    with pytest.raises(ValueError, match=match):
        build_guidance(replace(evidence, **changes))
