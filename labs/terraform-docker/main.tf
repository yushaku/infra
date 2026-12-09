resource "docker_network" "edge" {
  name = "${var.name}-edge"
}

resource "docker_network" "backend" {
  name     = "${var.name}-backend"
  internal = true
}

resource "docker_image" "nginx" {
  name         = "nginx:alpine"
  keep_locally = true
}

resource "docker_image" "python" {
  name         = "python:3.12-alpine"
  keep_locally = true
}

resource "docker_container" "api" {
  name  = "${var.name}-api"
  image = docker_image.python.image_id

  command = ["python", "/app/app.py"]

  upload {
    file    = "/app/app.py"
    content = file("${path.module}/files/app.py")
  }

  healthcheck {
    test     = ["CMD", "wget", "-qO-", "http://localhost:8080/api/health"]
    interval = "5s"
    retries  = 3
  }

  networks_advanced {
    name    = docker_network.backend.name
    aliases = ["api"]
  }
}

resource "docker_container" "ui" {
  name  = "${var.name}-ui"
  image = docker_image.nginx.image_id

  upload {
    file    = "/usr/share/nginx/html/index.html"
    content = file("${path.module}/files/index.html")
  }

  networks_advanced {
    name    = docker_network.backend.name
    aliases = ["ui"]
  }
}

resource "docker_container" "gateway" {
  name  = "${var.name}-gateway"
  image = docker_image.nginx.image_id

  upload {
    file    = "/etc/nginx/conf.d/default.conf"
    content = file("${path.module}/files/gateway.conf")
  }

  ports {
    internal = 80
    external = var.port
  }

  networks_advanced {
    name = docker_network.edge.name
  }

  networks_advanced {
    name = docker_network.backend.name
  }

  # nginx phân giải ui/api lúc khởi động; không có giá trị nào để tham chiếu
  depends_on = [docker_container.ui, docker_container.api]
}
