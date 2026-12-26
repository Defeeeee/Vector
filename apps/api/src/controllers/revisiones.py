"""
«Que la revise mi instructor» (migración 062, `services/revisiones.py`).

- `/revisiones`: con sesión, del alumno, contra su RLS. Crear, mandar otra versión, contestar, marcar un
  comentario como resuelto y borrar (el link muere ahí).
- `/publico/revisiones/{token}`: **sin guard**, lo que abre el link. Leer, comentar y marcar como vista. Un token
  que no existe y uno vencido dan el mismo 404.

Todo se escribe **con el service role** (la 062 no deja al alumno tocar la fila: podría ponerse solo el "visto") y
sólo después de comprobar de quién es la revisión: por el token, o por el id leído con el cliente del alumno.
"""
from __future__ import annotations

import asyncio
from datetime import datetime, timezone
from typing import Any, Dict, List
from uuid import UUID

from litestar import Controller, Request, Response, delete, get, post, put
from litestar.exceptions import ClientException, NotFoundException
from supabase import Client

from src.auth.guards import auth_guard
from src.services.avisos import enviar_aviso
from src.services.revisiones import (
    DURA,
    NO_EXISTE,
    TOPE_COMENTARIOS,
    TOPE_REVISIONES,
    ComentarioIn,
    ComentarioPublicoIn,
    ResueltoIn,
    RevisionIn,
    VistoIn,
    armar_aviso,
    token_con_forma,
    vigente,
    vista_propia,
    vista_publica,
)
from src.services.seguimientos import nombre_de_pila, nuevo_token
from src.supabase_client import SupabaseManager


def _ahora() -> datetime:
    return datetime.now(timezone.utc)


def _comentarios(cliente: Any, ids: List[str]) -> Dict[str, List[Dict[str, Any]]]:
    out: Dict[str, List[Dict[str, Any]]] = {i: [] for i in ids}
    if ids:
        filas = cliente.table("revision_comentarios").select("*").in_("revision_id", ids).order("created_at").execute().data
        for c in filas or []:
            out[str(c["revision_id"])].append(c)
    return out


def _comentar(revision: Dict[str, Any], autor: str, nombre: str, data: ComentarioIn) -> None:
    cliente = SupabaseManager.get_service_client()
    cuantos = cliente.table("revision_comentarios").select("id", count="exact", head=True).eq("revision_id", revision["id"]).execute()
    if (cuantos.count or 0) >= TOPE_COMENTARIOS:
        raise ClientException(detail="Esta navegación ya tiene demasiados comentarios.")
    cliente.table("revision_comentarios").insert({
        "revision_id": revision["id"], "autor": autor, "nombre": nombre, "version": revision["version"],
        "texto": data.texto, "ancla": data.ancla, "lat": data.lat, "lon": data.lon,
    }).execute()


class RevisionesController(Controller):
    path = "/revisiones"
    guards = [auth_guard]

    @staticmethod
    def _propia(cliente: Client, user_id: str, revision_id: UUID) -> Dict[str, Any]:
        filas = cliente.table("revisiones_navegacion").select("*").eq("id", str(revision_id)).eq("user_id", user_id).limit(1).execute().data
        if not filas or not vigente(filas[0], _ahora()):
            raise NotFoundException(NO_EXISTE)
        return filas[0]

    def _entera(self, cliente: Client, user_id: str, revision_id: UUID) -> Dict[str, Any]:
        fila = self._propia(cliente, user_id, revision_id)
        return vista_propia(fila, _comentarios(cliente, [str(fila["id"])])[str(fila["id"])])

    @get()
    async def listar(self, request: Request, supabase_client: Client) -> List[Dict[str, Any]]:
        user_id = str(request.state.user.id)

        def _leer() -> List[Dict[str, Any]]:
            filas = (
                supabase_client.table("revisiones_navegacion").select("*").eq("user_id", user_id)
                .gt("vence_at", _ahora().isoformat()).order("updated_at", desc=True).limit(TOPE_REVISIONES).execute().data or []
            )
            por = _comentarios(supabase_client, [str(f["id"]) for f in filas])
            return [vista_propia(f, por[str(f["id"])]) for f in filas]

        return await asyncio.to_thread(_leer)

    @post(status_code=201)
    async def crear(self, request: Request, supabase_client: Client, data: RevisionIn) -> Dict[str, Any]:
        user_id = str(request.state.user.id)

        def _crear() -> Dict[str, Any]:
            cuantas = supabase_client.table("revisiones_navegacion").select("id", count="exact", head=True).eq("user_id", user_id).gt("vence_at", _ahora().isoformat()).execute()
            if (cuantas.count or 0) >= TOPE_REVISIONES:
                raise ClientException(detail=f"Ya tenés {TOPE_REVISIONES} navegaciones para revisar. Borrá alguna para mandar otra.")
            perfil = supabase_client.table("profiles").select("first_name").eq("id", user_id).limit(1).execute().data
            filas = SupabaseManager.get_service_client().table("revisiones_navegacion").insert({
                "user_id": user_id, "token": nuevo_token(), "nombre": nombre_de_pila((perfil or [{}])[0].get("first_name")),
                "datos": data.datos.model_dump(mode="json"), "nota": data.nota, "vence_at": (_ahora() + DURA).isoformat(),
            }).execute().data
            if not filas:
                raise ClientException(detail="No se pudo crear la revisión.")
            return vista_propia(filas[0], [])

        return await asyncio.to_thread(_crear)

    @get("/{revision_id:uuid}")
    async def leer(self, request: Request, supabase_client: Client, revision_id: UUID) -> Dict[str, Any]:
        return await asyncio.to_thread(self._entera, supabase_client, str(request.state.user.id), revision_id)

    @put("/{revision_id:uuid}")
    async def otra_version(self, request: Request, supabase_client: Client, revision_id: UUID, data: RevisionIn) -> Dict[str, Any]:
        """El mismo link con la navegación corregida: lo "visto" era de la anterior."""
        user_id = str(request.state.user.id)

        def _guardar() -> Dict[str, Any]:
            fila = self._propia(supabase_client, user_id, revision_id)
            ahora = _ahora()
            SupabaseManager.get_service_client().table("revisiones_navegacion").update({
                "datos": data.datos.model_dump(mode="json"), "nota": data.nota, "version": fila["version"] + 1,
                "visto_at": None, "visto_por": None, "updated_at": ahora.isoformat(), "vence_at": (ahora + DURA).isoformat(),
            }).eq("id", str(revision_id)).eq("user_id", user_id).execute()
            return self._entera(supabase_client, user_id, revision_id)

        return await asyncio.to_thread(_guardar)

    @delete("/{revision_id:uuid}")
    async def borrar(self, request: Request, supabase_client: Client, revision_id: UUID) -> None:
        user_id = str(request.state.user.id)

        def _borrar() -> None:
            filas = supabase_client.table("revisiones_navegacion").delete().eq("id", str(revision_id)).eq("user_id", user_id).execute().data
            if not filas:
                raise NotFoundException(NO_EXISTE)

        await asyncio.to_thread(_borrar)

    @post("/{revision_id:uuid}/comentarios", status_code=201)
    async def contestar(self, request: Request, supabase_client: Client, revision_id: UUID, data: ComentarioIn) -> Dict[str, Any]:
        user_id = str(request.state.user.id)

        def _guardar() -> Dict[str, Any]:
            fila = self._propia(supabase_client, user_id, revision_id)
            _comentar(fila, "alumno", fila["nombre"], data)
            return self._entera(supabase_client, user_id, revision_id)

        return await asyncio.to_thread(_guardar)

    @post("/{revision_id:uuid}/comentarios/{comentario_id:uuid}/resuelto", status_code=200)
    async def resolver(self, request: Request, supabase_client: Client, revision_id: UUID, comentario_id: UUID, data: ResueltoIn) -> Dict[str, Any]:
        user_id = str(request.state.user.id)

        def _guardar() -> Dict[str, Any]:
            # La revisión se lee con el cliente del alumno: si no es suya, no se llega al service role.
            fila = self._propia(supabase_client, user_id, revision_id)
            filas = (
                SupabaseManager.get_service_client().table("revision_comentarios")
                .update({"resuelto_at": _ahora().isoformat() if data.resuelto else None})
                .eq("id", str(comentario_id)).eq("revision_id", str(fila["id"])).execute().data
            )
            if not filas:
                raise NotFoundException("Ese comentario no existe.")
            return self._entera(supabase_client, user_id, revision_id)

        return await asyncio.to_thread(_guardar)


def _por_token(token: str) -> Dict[str, Any]:
    if not token_con_forma(token):
        raise NotFoundException(NO_EXISTE)
    filas = SupabaseManager.get_service_client().table("revisiones_navegacion").select("*").eq("token", token).limit(1).execute().data
    if not filas or not vigente(filas[0], _ahora()):
        raise NotFoundException(NO_EXISTE)
    return filas[0]


def _publica(token: str) -> Response[Dict[str, Any]]:
    fila = _por_token(token)
    comentarios = _comentarios(SupabaseManager.get_service_client(), [str(fila["id"])])[str(fila["id"])]
    return Response(vista_publica(fila, comentarios), headers={"Cache-Control": "no-store"})


class RevisionesPublicasController(Controller):
    path = "/publico/revisiones"

    @get("/{token:str}")
    async def ver(self, token: str) -> Response[Dict[str, Any]]:
        return await asyncio.to_thread(_publica, token)

    @post("/{token:str}/comentarios", status_code=201)
    async def comentar(self, token: str, data: ComentarioPublicoIn) -> Response[Dict[str, Any]]:
        def _guardar() -> Response[Dict[str, Any]]:
            fila = _por_token(token)
            _comentar(fila, "revisor", data.nombre, data)
            enviar_aviso(str(fila["user_id"]), armar_aviso(token, data.nombre, True))
            return _publica(token)

        return await asyncio.to_thread(_guardar)

    @post("/{token:str}/visto", status_code=200)
    async def visto(self, token: str, data: VistoIn) -> Response[Dict[str, Any]]:
        def _guardar() -> Response[Dict[str, Any]]:
            fila = _por_token(token)
            # Con la versión en el filtro: si el alumno manda otra justo ahora, no queda marcada la que nadie vio.
            hechas = (
                SupabaseManager.get_service_client().table("revisiones_navegacion")
                .update({"visto_at": _ahora().isoformat(), "visto_por": data.nombre})
                .eq("id", fila["id"]).eq("version", data.version).execute().data
            )
            if not hechas:
                raise ClientException(detail="Mandaron otra versión mientras la mirabas. Actualizá la página.", status_code=409)
            if not fila.get("visto_at"):
                enviar_aviso(str(fila["user_id"]), armar_aviso(token, data.nombre, False))
            return _publica(token)

        return await asyncio.to_thread(_guardar)
