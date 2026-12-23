"""Who may see whom. Out-of-scope records answer 404 so IDs can't be probed."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import ApiError, not_found
from app.models import Employee, Team


def led_team_ids(db: Session, user: Employee) -> list[int]:
    if user.role == "admin":
        return list(db.scalars(select(Team.id)))
    if user.role == "team_lead":
        return list(db.scalars(select(Team.id).where(Team.lead_id == user.id)))
    return []


def resolve_team(db: Session, user: Employee, team_id: int | None) -> Team:
    """The team a lead asked for, or their first team."""
    ids = led_team_ids(db, user)
    if team_id is None:
        if not ids:
            raise ApiError(404, "NO_TEAM", "You don't lead a team yet.")
        team_id = ids[0]
    if team_id not in ids:
        raise not_found("Team")
    return db.get(Team, team_id)


def team_members(db: Session, team: Team) -> list[Employee]:
    """Active employees in the team, without its lead."""
    return list(db.scalars(
        select(Employee).where(Employee.team_id == team.id, Employee.status == "active",
                               Employee.id != (team.lead_id or 0)).order_by(Employee.name)))


def can_see_employee(db: Session, user: Employee, employee: Employee) -> bool:
    if user.role == "admin" or user.id == employee.id:
        return True
    return user.role == "team_lead" and employee.team_id in led_team_ids(db, user)


def scoped_employee(db: Session, user: Employee, employee_id: int) -> Employee:
    employee = db.get(Employee, employee_id)
    if employee is None or not can_see_employee(db, user, employee):
        raise not_found("Employee")
    return employee
