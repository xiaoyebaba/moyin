FROM python:3.12-slim
WORKDIR /opt/music-tagger
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY music_tagger.py batch_tagger.py library_tagger.py ./
ENTRYPOINT ["python", "/opt/music-tagger/batch_tagger.py"]

