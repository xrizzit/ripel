from sqlmodel import SQLModel, Field
from datetime import datetime
import uuid

class VehicleSession(SQLModel, table=True):
    id: str = Field(default_factory=lambda: str(uuid.uuid4()), primary_key=True)
    driver_name: str = Field(default="Unknown")
    vehicle_model: str = Field(default="Unknown Vehicle")
    created_at: datetime = Field(default_factory=datetime.utcnow)
    is_active: bool = Field(default=True)
    last_lat: float | None = Field(default=None)
    last_lon: float | None = Field(default=None)
