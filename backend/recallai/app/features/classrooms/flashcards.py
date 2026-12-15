from datetime import timedelta
from uuid import UUID, uuid5

import sqlalchemy as sa
from fastapi import APIRouter, Response

from app.features.accounts.router import Database
from app.features.classrooms import models as m
from app.features.classrooms.common import (
    Current,
    Page,
    PrivateRoute,
    actor_lock,
    fail,
    now,
    page_rows,
    paged,
    select_row,
    utc,
)
from app.features.classrooms.schemas import CardWrite, DeckCreate, DeckWrite

router = APIRouter(
    prefix="/me/flashcard-decks", tags=["flashcards"], route_class=PrivateRoute
)


def owned_deck(db, actor, deck_id, lock=False):
    deck = select_row(
        db,
        sa.select(m.Deck).where(m.Deck.id == deck_id, m.Deck.owner_id == actor.id),
        lock,
    )
    if deck is None:
        fail(404, "deck_not_found")
    return deck


def deck_dto(deck):
    return {"id": deck.id, "name": deck.name, "created_at": utc(deck.created_at)}


def card_dto(card):
    return {
        "id": card.id,
        "deck_id": card.deck_id,
        "front": card.front,
        "back": card.back,
        "created_at": utc(card.created_at),
        "updated_at": utc(card.updated_at),
    }


def deck_card(db, deck_id, card_id):
    card = db.scalar(
        sa.select(m.Card).where(m.Card.deck_id == deck_id, m.Card.id == card_id)
    )
    if card is None:
        fail(404, "flashcard_not_found")
    return card


@router.get("")
def list_decks(actor: Current, db: Database, page: Page):
    stmt = (
        sa.select(m.Deck)
        .where(m.Deck.owner_id == actor.id)
        .order_by(m.Deck.created_at.desc(), m.Deck.id)
    )
    rows, total = page_rows(db, stmt, page)
    return paged([deck_dto(deck) for (deck,) in rows], total)


@router.post("", status_code=201)
def create_deck(body: DeckCreate, actor: Current, db: Database, response: Response):
    deck = m.Deck(owner_id=actor.id, name=body.name)
    if body.client_request_id is not None:
        # Scope retries to this user without requiring a new idempotency table.
        actor_lock(db, actor)
        deck.id = uuid5(actor.id, f"flashcard-deck:{body.client_request_id}")
        saved = db.scalar(
            sa.select(m.Deck)
            .where(m.Deck.id == deck.id, m.Deck.owner_id == actor.id)
            .with_for_update()
        )
        if saved is not None:
            rows = db.execute(
                sa.select(m.Card.front, m.Card.back)
                .where(m.Card.deck_id == deck.id)
                .order_by(m.Card.created_at.desc(), m.Card.id)
                .limit(11)
            )
            if saved.name != body.name or list(rows) != [
                (card.front, card.back) for card in body.cards
            ]:
                fail(409, "deck_request_conflict")
            response.status_code = 200
            return deck_dto(saved)
    db.add(deck)
    db.flush()
    if body.cards:
        # The existing reader lists newest first. Preserve the preview's order.
        at = now()
        db.add_all(
            m.Card(
                deck_id=deck.id,
                front=card.front,
                back=card.back,
                created_at=at - timedelta(microseconds=index),
            )
            for index, card in enumerate(body.cards)
        )
    result = deck_dto(deck)
    db.commit()
    return result


@router.get("/{deck_id}")
def get_deck(deck_id: UUID, actor: Current, db: Database):
    return deck_dto(owned_deck(db, actor, deck_id))


@router.put("/{deck_id}")
def update_deck(deck_id: UUID, body: DeckWrite, actor: Current, db: Database):
    deck = owned_deck(db, actor, deck_id, True)
    deck.name = body.name
    result = deck_dto(deck)
    db.commit()
    return result


@router.delete("/{deck_id}", status_code=204)
def delete_deck(deck_id: UUID, actor: Current, db: Database):
    db.delete(owned_deck(db, actor, deck_id, True))
    db.commit()
    return Response(status_code=204)


@router.get("/{deck_id}/cards")
def list_cards(deck_id: UUID, actor: Current, db: Database, page: Page):
    owned_deck(db, actor, deck_id)
    stmt = (
        sa.select(m.Card)
        .where(m.Card.deck_id == deck_id)
        .order_by(m.Card.created_at.desc(), m.Card.id)
    )
    rows, total = page_rows(db, stmt, page)
    return paged([card_dto(card) for (card,) in rows], total)


@router.post("/{deck_id}/cards", status_code=201)
def create_card(deck_id: UUID, body: CardWrite, actor: Current, db: Database):
    owned_deck(db, actor, deck_id, True)
    card = m.Card(deck_id=deck_id, front=body.front, back=body.back)
    db.add(card)
    db.flush()
    result = card_dto(card)
    db.commit()
    return result


@router.put("/{deck_id}/cards/{card_id}")
def update_card(
    deck_id: UUID, card_id: UUID, body: CardWrite, actor: Current, db: Database
):
    owned_deck(db, actor, deck_id, True)
    card = deck_card(db, deck_id, card_id)
    card.front, card.back, card.updated_at = body.front, body.back, now()
    result = card_dto(card)
    db.commit()
    return result


@router.delete("/{deck_id}/cards/{card_id}", status_code=204)
def delete_card(deck_id: UUID, card_id: UUID, actor: Current, db: Database):
    owned_deck(db, actor, deck_id, True)
    db.delete(deck_card(db, deck_id, card_id))
    db.commit()
    return Response(status_code=204)
