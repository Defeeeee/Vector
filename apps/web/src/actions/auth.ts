"use server";

import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { COOKIE_HUBO_SESION, DURACION_MARCA_S, DURACION_SESION_S, volverSeguro, dominioDeCookie, hostDelPedido } from "@/lib/sesion";

const AUTH_URL = process.env.NEXT_PUBLIC_AUTH_URL || "https://auth.vectoraero.ar";

/**
 * El `Origin` del navegador, para que el backend vuelva a la misma web (`web_de_origen`): una
 * server action no lo manda, y con dos dominios vivos el link de Google o de recuperar
 * contraseña tiene que volver al que usó el piloto.
 */
async function origenDelPedido(): Promise<Record<string, string>> {
  const host = hostDelPedido(await headers());
  return host ? { Origin: `https://${host}` } : {};
}

export async function login(formData: FormData) {
  const email = formData.get("email");
  const password = formData.get("password");

  if (!email || !password) {
    return { error: "Email and password are required" };
  }

  try {
    const response = await fetch(`${AUTH_URL}/login`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ email, password }),
    });

    const data = await response.json();

    if (!response.ok) {
      console.log("login: Response not OK", data);
      return { error: data.detail || "Invalid credentials" };
    }

    const token = data.access_token;

    if (!token) {
      return { error: "Authentication failed: No token received" };
    }

    await setSession(token, data.refresh_token, 60 * 60 * 24);


  } catch (error) {
    console.error("Login error:", error);
    return { error: "An unexpected error occurred" };
  }

  // A la pantalla de antes, si el login llegó con `volver` (3.15.0); si no, al inicio.
  redirect(volverSeguro(formData.get("volver") as string | null) ?? "/dashboard");
}

export async function register(formData: FormData) {
  const email = formData.get("email");
  const password = formData.get("password");
  const first_name = formData.get("first_name");
  const last_name = formData.get("last_name");

  if (!email || !password || !first_name || !last_name) {
    return { error: "Todos los campos son obligatorios" };
  }

  try {
    const response = await fetch(`${AUTH_URL}/register`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ email, password, first_name, last_name }),
    });

    const data = await response.json();

    if (!response.ok) {
      return { error: data.detail || "Error en la registración" };
    }

    const token = data.access_token;

    if (token) {
      (await cookies()).set("session_token", token, {
        httpOnly: true,
        secure: true,
        sameSite: "lax",
        maxAge: 60 * 60 * 24,
        path: "/",
      });
    }

    if (data.refresh_token) {
      (await cookies()).set("refresh_token", data.refresh_token, {
        httpOnly: true,
        secure: true,
        sameSite: "lax",
        maxAge: DURACION_SESION_S,
        path: "/",
      });
    }

    // If we have a token, we could redirect, but let's return success 
    // to show the "Verify Email" message as requested.
    return { success: true };

  } catch (error) {
    console.error("Registration error:", error);
    return { error: "Ocurrió un error inesperado" };
  }
}

export async function recoverPassword(formData: FormData) {
  const email = formData.get("email");

  if (!email) {
    return { error: "Email es requerido" };
  }

  try {
    const response = await fetch(`${AUTH_URL}/recover`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...(await origenDelPedido()),
      },
      body: JSON.stringify({ email }),
    });

    if (!response.ok) {
      const data = await response.json();
      return { error: data.detail || "Error enviando correo de recuperación" };
    }

    return { success: true };
  } catch (error) {
    console.error("Recovery error:", error);
    return { error: "Ocurrió un error inesperado" };
  }
}

export async function updatePassword(formData: FormData) {
  const password = formData.get("password");
  const token = await getSessionToken();

  if (!password) {
    return { error: "La contraseña es requerida" };
  }

  if (!token) {
    return { error: "No hay una sesión activa para actualizar la contraseña" };
  }

  try {
    const response = await fetch(`${AUTH_URL}/update-password`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${token}`
      },
      body: JSON.stringify({ password }),
    });

    if (!response.ok) {
      const data = await response.json();
      return { error: data.detail || "Error actualizando la contraseña" };
    }

    return { success: true };
  } catch (error) {
    console.error("Update password error:", error);
    return { error: "Ocurrió un error inesperado" };
  }
}

export async function logout(arg?: string | FormData) {
  const redirectTo = typeof arg === "string" ? arg : "/";
  const cookieStore = await cookies();
  const domain = dominioDeCookie(hostDelPedido(await headers()));
  
  cookieStore.set("session_token", "", {
    path: "/",
    domain: domain,
    maxAge: 0,
    expires: new Date(0),
  });
  
  cookieStore.set("refresh_token", "", {
    path: "/",
    domain: domain,
    maxAge: 0,
    expires: new Date(0),
  });
  // Cerrar sesión a mano no es expirar: el próximo login no tiene que decir "tu sesión expiró".
  cookieStore.set(COOKIE_HUBO_SESION, "", { path: "/", domain, maxAge: 0, expires: new Date(0) });

  redirect(redirectTo);
}

export async function getGoogleLoginUrl() {
  try {
    const response = await fetch(`${AUTH_URL}/login/google`, { headers: await origenDelPedido() });
    const data = await response.json();
    
    if (!response.ok) {
      return { error: data.detail || "Error getting Google login URL" };
    }
    
    return { url: data.url };
  } catch (error) {
    console.error("Google login error:", error);
    return { error: "An unexpected error occurred" };
  }
}

/**
 * El token de la sesión: la cookie de la web o, si el pedido lo trae, el `Authorization: Bearer`
 * de la app de iOS (0.10), para que las rutas `/api/app/*` usen las mismas funciones del servidor
 * (`apiFetch`, las de los planes) sin copiarlas. Un navegador no manda ese encabezado solo: otra
 * página no puede ponerlo sin pasar por CORS, así que no abre nada nuevo.
 */
export async function getSessionToken() {
  const auth = (await headers()).get("authorization");
  if (auth?.startsWith("Bearer ")) return auth.slice(7).trim() || undefined;
  return (await cookies()).get("session_token")?.value;
}

export async function setSession(token: string, refresh_token?: string, maxAge: number = 60 * 60 * 24) {
  const cookieStore = await cookies();
  
  // In production, we use the root domain to ensure availability across subdomains
  const domain = dominioDeCookie(hostDelPedido(await headers()));
  const isSecure = process.env.NODE_ENV === "production";
  

  try {
    cookieStore.set("session_token", token, {
      httpOnly: true,
      secure: isSecure,
      sameSite: "lax",
      maxAge: maxAge,
      path: "/",
      domain: domain,
    });

    if (refresh_token) {
      cookieStore.set("refresh_token", refresh_token, {
        httpOnly: true,
        secure: isSecure,
        sameSite: "lax",
        maxAge: DURACION_SESION_S,
        path: "/",
        domain: domain,
      });
      cookieStore.set(COOKIE_HUBO_SESION, "1", {
        httpOnly: true,
        secure: isSecure,
        sameSite: "lax",
        maxAge: DURACION_MARCA_S,
        path: "/",
        domain: domain,
      });
    }
  } catch (error) {
    console.error("setSession: ERROR setting cookies:", error);
  }
}
