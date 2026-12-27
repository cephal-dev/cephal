# syntax=docker/dockerfile:1
FROM golang:1.25 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/cephal-server .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/cephal-server /cephal-server
ENV CEPHAL_DATA=/data CEPHAL_ADDR=:8080
VOLUME /data
EXPOSE 8080
USER nonroot
ENTRYPOINT ["/cephal-server"]
CMD ["serve"]
