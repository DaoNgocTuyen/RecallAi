"""Teacher's classroom overview. Only graded submissions contribute to score means."""

from collections import Counter, defaultdict
from uuid import UUID

import sqlalchemy as sa
from fastapi import APIRouter

from app.features.accounts.models import User
from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.classes import owned_class
from app.features.classrooms.common import PrivateRoute, Teacher
from app.features.classrooms.member_insights import average_score, graded_rows, plain
from app.features.learning_guidance.individual import stem_concept

router = APIRouter(tags=["classroom-results"], route_class=PrivateRoute)


def review_counts(db, attempt_ids):
    """Batch by item so a large frozen question is not loaded once per learner."""
    counts = defaultdict(Counter)
    if not attempt_ids:
        return counts
    students_by_item = defaultdict(list)
    misses = (
        sa.select(m.Attempt.student_id, m.AssignmentItem.id)
        .select_from(m.Attempt)
        .join(m.Answer, m.Answer.attempt_id == m.Attempt.id)
        .join(
            m.AssignmentItem,
            sa.and_(
                m.AssignmentItem.assignment_id == m.Attempt.assignment_id,
                m.AssignmentItem.id == m.Answer.item_id,
            ),
        )
        .where(
            m.Attempt.id.in_(attempt_ids),
            m.Answer.choice_id != m.AssignmentItem.correct_choice_id,
        )
    )
    for student_id, item_id in db.execute(misses):
        students_by_item[item_id].append(student_id)

    if students_by_item:
        questions = (
            sa.select(
                m.AssignmentItem.id,
                m.AssignmentItem.chapter_label_snapshot,
                m.AssignmentItem.content_json["blocks"],
            )
            .where(m.AssignmentItem.id.in_(list(students_by_item)))
            .execution_options(yield_per=5)
        )
        for item_id, chapter, blocks in db.execute(questions):
            concept = stem_concept(plain(blocks, 280), chapter)
            for student_id in students_by_item[item_id]:
                counts[student_id][(chapter, concept)] += 1
    return counts


def priority(pair):
    (chapter, concept), count = pair
    return -count, chapter.casefold(), concept.casefold(), chapter, concept


@router.get("/classrooms/{classroom_id}/dashboard")
def dashboard(classroom_id: UUID, actor: Teacher, db: Database):
    owned_class(db, actor, classroom_id)
    roster = db.execute(
        sa.select(m.Member.student_id, User.full_name)
        .join(User, User.id == m.Member.student_id)
        .where(m.Member.classroom_id == classroom_id, m.Member.status == "active")
        .order_by(sa.func.lower(User.full_name), m.Member.student_id)
    ).all()
    members = {row.student_id for row in roster}
    graded = [row for row in graded_rows(db, classroom_id) if row.student_id in members]
    by_student = defaultdict(list)
    for row in graded:
        by_student[row.student_id].append(row.score_percent)
    topics = review_counts(db, [row.id for row in graded if row.wrong_count])
    errors, affected = Counter(), Counter()
    items = []
    for student_id, name in roster:
        scores = by_student.get(student_id, [])
        gaps = topics[student_id]
        # All observed mistakes count in the class roll-up, not just the top 3.
        errors.update(gaps)
        affected.update(gaps.keys())
        items.append(
            {
                "student_id": student_id,
                "full_name": name,
                "submission_count": len(scores),
                "average_score": average_score(scores),
                "topics": [
                    {
                        "chapter": chapter,
                        "concept": concept,
                        "wrong_count": count,
                        "recurring": count >= 2,
                    }
                    for (chapter, concept), count in sorted(gaps.items(), key=priority)[
                        :3
                    ]
                ],
            }
        )
    ranked = sorted(
        errors.items(), key=lambda pair: (-affected[pair[0]], *priority(pair))
    )
    return {
        "enrolled_count": len(roster),
        "graded_student_count": len(by_student),
        "submission_count": len(graded),
        "average_score": average_score([row.score_percent for row in graded]),
        "items": items,
        "topics": [
            {
                "chapter": chapter,
                "concept": concept,
                "wrong_count": count,
                "student_count": affected[(chapter, concept)],
            }
            for (chapter, concept), count in ranked[:5]
        ],
    }
