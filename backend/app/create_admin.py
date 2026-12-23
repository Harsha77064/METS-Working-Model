"""Create an admin account for the dashboard. Start here with an empty database.

    python -m app.create_admin

Asks for the details and the password in the terminal. Everyone else is added
from the dashboard: Employees -> Add employee.
"""

import getpass
import re
import sys

from sqlalchemy import func, or_, select

from app.services.audit import audit
from app.core.db import SessionLocal
from app.models import Employee
from app.core.security import hash_password
from app.services.payroll import add_standard_components
from app.core.timeutil import today_local


def create_admin(db, code: str, name: str, email: str | None, password: str) -> Employee:
    """Raises ValueError with a message when something is wrong."""
    code, name, email = code.strip(), name.strip(), (email or "").strip() or None
    if not re.fullmatch(r"[A-Za-z0-9-]{2,30}", code):
        raise ValueError("The login ID needs 2 to 30 letters, numbers or dashes.")
    if not name:
        raise ValueError("Enter a name.")
    if len(password) < 8 or len(password.encode()) > 72:
        raise ValueError("The password needs 8 to 72 characters.")
    taken = [func.lower(Employee.code) == code.lower()]
    if email:
        taken.append(func.lower(Employee.email) == email.lower())
    if db.scalar(select(Employee.id).where(or_(*taken))):
        raise ValueError("That login ID or email is already in use.")
    admin = Employee(code=code, name=name, email=email, role="admin", joined_on=today_local(),
                     password_hash=hash_password(password))
    db.add(admin)
    db.flush()
    add_standard_components(db)
    audit(db, admin, "employee.create", "employee", admin.id, code=code)
    db.commit()
    return admin


def main() -> None:
    print("Create an admin for the METS dashboard")
    name = input("Full name: ")
    code = input("Login ID (for example ADMIN-1): ")
    email = input("Email (optional, also works as the login): ")
    password = getpass.getpass("Password, at least 8 characters (nothing shows while you type): ")
    if password != getpass.getpass("Type the password again: "):
        sys.exit("The passwords are different. Nothing was created.")
    with SessionLocal() as db:
        try:
            admin = create_admin(db, code, name, email, password)
        except ValueError as e:
            sys.exit(f"{e} Nothing was created.")
        print(f"Done. Sign in to the dashboard with {admin.code}" + (f" or {admin.email}." if admin.email else "."))


if __name__ == "__main__":
    main()
