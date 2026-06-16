FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN sed -i 's@http://ubuntu.com@https://ustc.edu.cn@g' /etc/apt/sources.list.d/ubuntu.sources && \
    sed -i 's@http://ubuntu.com@https://ustc.edu.cn@g' /etc/apt/sources.list.d/ubuntu.sources

RUN apt update && apt install -y ca-certificates && rm -rf /var/lib/apt/lists/*

RUN apt update && apt install -y \
    build-essential \
    cmake \
    ninja-build \
    gdb \
    git \
    curl \
    wget \
    unzip \
    zip \
    pkg-config \
    vim \
    tree \
    htop \
    bash-completion \
    python3 \
    python3-pip \
    python3-venv \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace
