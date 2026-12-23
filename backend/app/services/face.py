"""Face verification.

The first version stores every selfie and treats it as a match ("stub"
provider). To use a real provider (AWS Rekognition, Azure Face, ...), replace
verify_face(): compare `image` against employee.face_reference_path and
return matched=False when it is not the same person.
"""

from dataclasses import dataclass

from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import Employee, FaceCapture
from app.services.storage import save_image


@dataclass
class FaceResult:
    matched: bool
    provider: str
    capture: FaceCapture


def verify_face(db: Session, employee: Employee, image: bytes, ext: str, purpose: str) -> FaceResult:
    path = save_image(image, ext, f"selfies/{employee.id}")
    matched = True  # stub: replace with a real comparison
    capture = FaceCapture(
        employee_id=employee.id, purpose=purpose, path=path, matched=matched, provider=settings.face_provider
    )
    db.add(capture)
    db.flush()
    return FaceResult(matched=matched, provider=settings.face_provider, capture=capture)
