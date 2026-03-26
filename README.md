# Ripel V2V: Real-time Collision Avoidance System

Ripel is a production-grade Vehicle-to-Vehicle (V2V) radar and collision avoidance system built with **FastAPI**, **Redis**, and **Flutter**.

## Features
- **Real-Time Telemetry:** Tracks physical vectors (Speed, Heading, GPS Coordinates) of nearby vehicles using OpenStreetMap & Geolocator.
- **Physics Engine:** Evaluates an advanced **Time-To-Collision (TTC)** matrix to instantly warn drivers of intercept vectors, replacing standard radial bounding boxes.
- **Unified Full-Stack Delivery:** Seamlessly serves the compiled Flutter Progressive Web App alongside the Python WebSocket streams cleanly on a single port for limitless physical Hotspot & Tunnel deployments.

## Architecture
- **Backend (`/ripel_backend`)**: Python 3, FastAPI, Redis Geo-Spacial Databases, and SQLite (SQLModel) User Profiles.
- **Frontend (`/ripel_app`)**: Dart, Flutter Web, `flutter_map` (OpenStreetMap).

## How to Run

1. **Spin up the Backend Engine (and Web Server)**
```bash
cd ripel_backend
pip install -r requirements.txt
python -m uvicorn server:app --host 0.0.0.0 --port 8000
```

2. **Access the App**
Open a web browser on any device in the same network and navigate to `http://<YOUR_IP>:8000`. 
```
