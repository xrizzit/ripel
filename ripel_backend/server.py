import asyncio
import json
from fastapi import FastAPI, WebSocket, WebSocketDisconnect, Depends
from sqlmodel import Session
import fakeredis.aioredis as redis

from database import create_db_and_tables, get_session
from models import VehicleSession

from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
import os

app = FastAPI()

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.on_event("startup")
def on_startup():
    create_db_and_tables()

# Embedded fake redis for instant prototyping without local server
redis_client = redis.FakeRedis(decode_responses=True)

from pydantic import BaseModel

class SessionCreate(BaseModel):
    driver_name: str
    vehicle_model: str

@app.post("/sessions")
def create_session(data: SessionCreate, session: Session = Depends(get_session)):
    new_session = VehicleSession(
        driver_name=data.driver_name, 
        vehicle_model=data.vehicle_model
    )
    session.add(new_session)
    session.commit()
    session.refresh(new_session)
    return {"session_id": new_session.id}

import math

def calculate_ttc(lat1, lon1, head1, speed1, lat2, lon2, head2, speed2):
    # Convert lat/lon to rough meters (1 deg lat = ~111km, 1 deg lon = ~111km * cos(lat))
    lon_scale = math.cos(math.radians(lat1))
    
    # Relative position in meters
    rx = (lon2 - lon1) * 111320 * lon_scale
    ry = (lat2 - lat1) * 111320
    
    # Convert heading (0 is North, 90 is East) and speed to X/Y velocity vectors in m/s
    vx1 = speed1 * math.sin(math.radians(head1))
    vy1 = speed1 * math.cos(math.radians(head1))
    
    vx2 = speed2 * math.sin(math.radians(head2))
    vy2 = speed2 * math.cos(math.radians(head2))
    
    # Relative velocity
    rvx = vx2 - vx1
    rvy = vy2 - vy1
    
    # Dot products
    dot_pos_vel = (rx * rvx) + (ry * rvy)
    vel_sq = (rvx**2) + (rvy**2)
    
    if vel_sq == 0:
        return float('inf'), float('inf') # Parallel matching speed or stationary
        
    ttc = -dot_pos_vel / vel_sq
    
    if ttc < 0:
        return float('inf'), float('inf') # Moving away
        
    # Closest Distance Approach at TTC (in meters)
    closest_dist = math.sqrt(((rx + rvx * ttc)**2) + ((ry + rvy * ttc)**2))
    return ttc, closest_dist

@app.websocket("/ws/{car_id}")
async def websocket_endpoint(websocket: WebSocket, car_id: str, db: Session = Depends(get_session)):
    await websocket.accept()
    
    # Lookup driver info from SQLite
    db_session = db.get(VehicleSession, car_id)
    driver_name = db_session.driver_name if db_session else "Unknown"
    vehicle_model = db_session.vehicle_model if db_session else "Car"
    
    try:
        while True:
            data = await websocket.receive_text()
            payload = json.loads(data)
            
            lat = payload['lat']
            lon = payload['lon']
            speed = payload.get('speed', 0.0)
            heading = payload.get('heading', 0.0)
            
            # Save GPS coordinates
            await redis_client.geoadd('expressway_traffic', (lon, lat, car_id))
            # Save Vector Data & Profile to hash
            await redis_client.hset(f"car:data:{car_id}", mapping={
                "speed": speed, 
                "heading": heading,
                "driver_name": driver_name,
                "vehicle_model": vehicle_model
            })
            
            # Check for any other car_id within a 2.0 km radius for Map display
            nearby_cars = await redis_client.georadius(
                'expressway_traffic', lon, lat, 2.0, unit='km', withdist=True, withcoord=True
            )
            
            danger = False
            target_car = None
            min_dist = float('inf')
            
            vehicles_data = []
            
            for car in nearby_cars:
                other_car_id = car[0]
                dist = float(car[1])
                other_lon, other_lat = car[2]
                
                if other_car_id != car_id:
                    # Fetch their vector data!
                    other_data = await redis_client.hgetall(f"car:data:{other_car_id}")
                    other_speed = 0.0
                    other_heading = 0.0
                    other_name = "Unknown"
                    other_model = "Car"
                    
                    if other_data:
                        other_speed = float(other_data.get('speed', 0.0))
                        other_heading = float(other_data.get('heading', 0.0))
                        other_name = other_data.get('driver_name', 'Unknown')
                        other_model = other_data.get('vehicle_model', 'Car')
                        
                        ttc, closest_m = calculate_ttc(lat, lon, heading, speed, other_lat, other_lon, other_heading, other_speed)
                        
                        # Danger Envelope
                        if (0 <= ttc <= 15 and closest_m <= 15.0) or (dist < 0.02 and (speed > 1.0 or other_speed > 1.0)):
                            danger = True
                            if dist < min_dist:
                                min_dist = dist
                                target_car = other_car_id

                    vehicles_data.append({
                        "id": other_car_id,
                        "dist": dist,
                        "lat": other_lat,
                        "lon": other_lon,
                        "speed": other_speed,
                        "heading": other_heading,
                        "driver_name": other_name,
                        "vehicle_model": other_model
                    })
            
            if danger:
                await websocket.send_json({
                    "status": "DANGER",
                    "distance_km": min_dist,
                    "target": target_car,
                    "nearby": vehicles_data
                })
            else:
                await websocket.send_json({
                    "status": "SAFE",
                    "nearby": vehicles_data
                })
                
    except WebSocketDisconnect:
        await redis_client.zrem('expressway_traffic', car_id)
        await redis_client.delete(f"car:data:{car_id}")
    except Exception as e:
        print(f"Error: {e}")
        try:
            await websocket.close()
        except:
            pass

from fastapi.responses import FileResponse
# Mount dynamic flutter client folder
flutter_build_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "ripel_app6", "build", "web"))

# Specific catch for the base root to serve index.html
@app.get("/")
async def root():
    return FileResponse(os.path.join(flutter_build_dir, "index.html"))

# Catch all static files
app.mount("/", StaticFiles(directory=flutter_build_dir, html=True), name="static")
