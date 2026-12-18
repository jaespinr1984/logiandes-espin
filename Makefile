# LogiAndes · interfaz de operación.  En MSYS2: pacman -S make   (sin make: bash scripts/plataforma/up.sh)
SHELL := bash
.PHONY: ayuda estado up test load chaos down infra-validar
ayuda:          ## muestra esta ayuda
	@grep -E '^[a-z-]+:.*##' Makefile | sed 's/:.*##/  /'
up:             ## levanta toda la plataforma desde cero y mide el tiempo
	@bash scripts/plataforma/up.sh
test:           ## prueba de humo: pedido de extremo a extremo con token válido
	@bash scripts/plataforma/test.sh
load:           ## prueba de carga: de la media al pico de 3x y vuelta
	@bash scripts/plataforma/carga.sh
chaos:          ## tres experimentos de fallo con carga media
	@bash chaos/todo.sh
down:           ## destruye la plataforma y sus datos
	@bash scripts/plataforma/down.sh
infra-validar:  ## valida el código OpenTofu de AWS sin desplegar nada
	@cd infra/envs/dev && tofu init -backend=false && tofu validate
estado:         ## radiografía del flujo de un pedido (solo lectura)
	@bash scripts/plataforma/estado.sh
