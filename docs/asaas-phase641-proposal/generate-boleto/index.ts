import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { resolveOrderChargeAmount } from "../_shared/authorization.ts";
import { GATEWAY_CONFLICT_MESSAGE, legacyGatewayIssueAllowed } from "../_shared/orderGatewayExclusivity.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

interface BoletoRequest {
  orderId: string;
  amount: number;
  storeOwnerId: string;
  customerName: string;
  customerEmail: string;
  customerCpf?: string;
  customerAddress?: {
    zipCode: string;
    street: string;
    number: string;
    neighborhood: string;
    city: string;
    state: string;
  };
  customerPhone?: string;
  description?: string;
}

// Helper function to calculate next business day
function addBusinessDays(date: Date, days: number): Date {
  const result = new Date(date);
  let addedDays = 0;
  
  while (addedDays < days) {
    result.setDate(result.getDate() + 1);
    const dayOfWeek = result.getDay();
    // Skip weekends (0 = Sunday, 6 = Saturday)
    if (dayOfWeek !== 0 && dayOfWeek !== 6) {
      addedDays++;
    }
  }
  
  return result;
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    // Authentication check
    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) {
      console.log("Missing or invalid authorization header");
      return new Response(
        JSON.stringify({ error: "Não autorizado" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Verify the JWT token
    const supabaseAuth = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader } }
    });
    
    const token = authHeader.replace("Bearer ", "");
    const { data: claimsData, error: claimsError } = await supabaseAuth.auth.getClaims(token);
    
    if (claimsError || !claimsData?.claims) {
      console.log("Invalid token:", claimsError?.message);
      return new Response(
        JSON.stringify({ error: "Token inválido" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    console.log("Authenticated user:", claimsData.claims.sub);

    // Use service role for database operations
    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    const { 
      orderId, 
      amount, 
      storeOwnerId, 
      customerName, 
      customerEmail,
      customerCpf,
      customerPhone,
      customerAddress,
      description 
    } = await req.json() as BoletoRequest;

    console.log("Boleto request received:", { orderId });

    // Validate required fields
    if (!orderId || !storeOwnerId) {
      return new Response(
        JSON.stringify({ error: "Parâmetros obrigatórios não informados (orderId, storeOwnerId)" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // IDOR protection: ensure the order belongs to the claimed store owner.
    // The charge amount is ALWAYS derived from the persisted order total;
    // any client-supplied amount is ignored.
    let validAmount: number;
    {
      const { data: orderRow, error: orderErr } = await supabase
        .from("orders")
        .select("store_owner_id, total_amount, customer_id, payment_status, status, created_at")
        .eq("id", orderId)
        .maybeSingle();
      if (orderErr || !orderRow || orderRow.store_owner_id !== storeOwnerId) {
        return new Response(
          JSON.stringify({ error: "Pedido não pertence à loja informada" }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
      // Caller binding: only the store owner, a Master/admin, the order's own
      // customer, or (for guest orders) the checkout that just created a still
      // unpaid order may request a charge with this store's credentials.
      const callerId = (claimsData.claims.sub as string | undefined) ?? null;
      let callerAllowed = false;
      if (callerId && (callerId === orderRow.store_owner_id || callerId === orderRow.customer_id)) {
        callerAllowed = true;
      } else if (callerId) {
        const { data: isAdmin } = await supabase.rpc("has_role", { _user_id: callerId, _role: "admin" });
        callerAllowed = isAdmin === true;
      }
      if (!callerAllowed && !orderRow.customer_id) {
        const ageMs = Date.now() - new Date(orderRow.created_at as string).getTime();
        callerAllowed = orderRow.payment_status !== "approved" && orderRow.status !== "cancelled" &&
          Number.isFinite(ageMs) && ageMs >= 0 && ageMs < 2 * 60 * 60 * 1000;
      }
      if (!callerAllowed) {
        return new Response(
          JSON.stringify({ error: "Sem permissão para este pedido" }),
          { status: 403, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
      try {
        validAmount = resolveOrderChargeAmount(orderRow.total_amount);
      } catch {
        return new Response(
          JSON.stringify({ error: "Valor do pedido inválido." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
    }

    if (!customerName || !customerEmail) {
      return new Response(
        JSON.stringify({ error: "Nome e e-mail do cliente são obrigatórios para gerar boleto" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    console.log("Amount derived from order:", { orderId, validAmount });

    // Fetch merchant payment settings
    const { data: paymentSettings, error: settingsError } = await supabase
      .from("payment_settings")
      .select("*")
      .eq("user_id", storeOwnerId)
      .single();

    if (settingsError || !paymentSettings) {
      console.error("Payment settings error:", settingsError);
      return new Response(
        JSON.stringify({ error: "Configurações de pagamento não encontradas" }),
        { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Check if Mercado Pago is enabled and has access token
    if (!paymentSettings.mercadopago_access_token || !paymentSettings.mercadopago_enabled) {
      return new Response(
        JSON.stringify({ error: "Mercado Pago não está configurado para este lojista" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Check if boleto is enabled
    if (!paymentSettings.boleto_enabled) {
      return new Response(
        JSON.stringify({ error: "Boleto não está habilitado nas configurações de pagamento" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Asaas x existing gateways (migration 0103): the order is claimed for this gateway, under the shared per-order
    // lock, before anything is sent. An order that has an Asaas charge, or any failure here, sends nothing.
    if (!(await legacyGatewayIssueAllowed(supabase, orderId, "mercadopago_boleto"))) {
      return new Response(
        JSON.stringify({ error: GATEWAY_CONFLICT_MESSAGE }),
        { status: 409, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // Calculate expiration date (2 business days from now)
    const expiresAt = addBusinessDays(new Date(), 2);
    expiresAt.setHours(23, 59, 59, 999);

    // Generate identification number (use CPF if available, or generate a placeholder)
    // For Mercado Pago, CPF is required for boleto
    const identificationType = "CPF";
    const identificationNumber = customerCpf?.replace(/\D/g, "") || "00000000000";

    // Create boleto payment with Mercado Pago
    const idempotencyKey = `boleto-${orderId}-${Date.now()}-${crypto.randomUUID()}`;
    
    // Build payer address object (required for boleto)
    const payerAddress = customerAddress ? {
      zip_code: customerAddress.zipCode?.replace(/\D/g, "") || "00000000",
      street_name: customerAddress.street || "Rua não informada",
      street_number: customerAddress.number || "S/N",
      neighborhood: customerAddress.neighborhood || "Bairro não informado",
      city: customerAddress.city || "Cidade não informada",
      federal_unit: customerAddress.state?.toUpperCase() || "SP",
    } : {
      zip_code: "00000000",
      street_name: "Endereço não informado",
      street_number: "S/N",
      neighborhood: "Bairro não informado",
      city: "Cidade não informada",
      federal_unit: "SP",
    };

    const mpPayload = {
      transaction_amount: validAmount,
      description: description || `Pedido ${orderId.substring(0, 8)}`,
      payment_method_id: "bolbradesco", // Boleto Bradesco (most common)
      payer: {
        email: customerEmail,
        first_name: customerName.split(" ")[0],
        last_name: customerName.split(" ").slice(1).join(" ") || customerName.split(" ")[0],
        identification: {
          type: identificationType,
          number: identificationNumber,
        },
        address: payerAddress,
      },
      date_of_expiration: expiresAt.toISOString(),
    };
    
    console.log("Mercado Pago boleto request prepared:", { orderId });
    
    const mpResponse = await fetch("https://api.mercadopago.com/v1/payments", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${paymentSettings.mercadopago_access_token}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": idempotencyKey,
      },
      body: JSON.stringify(mpPayload),
    });

    const mpData = await mpResponse.json();

    if (!mpResponse.ok) {
      console.error("Mercado Pago error:", { status: mpResponse?.status, code: mpData?.error, cause: mpData?.cause?.[0]?.code });
      
      // Handle specific error messages
      let errorMessage = "Erro ao gerar boleto no Mercado Pago";
      if (mpData.message) {
        errorMessage = mpData.message;
      }
      if (mpData.cause && mpData.cause.length > 0) {
        const causes = mpData.cause.map((c: any) => c.description || c.code).join(", ");
        errorMessage += `: ${causes}`;
      }
      
      return new Response(
        JSON.stringify({ error: "Erro ao gerar boleto. Tente novamente." }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    console.log("Mercado Pago boleto response:", { id: mpData?.id, status: mpData?.status, status_detail: mpData?.status_detail });

    // Check if payment was rejected
    if (mpData.status === "rejected") {
      console.error("Boleto was rejected by Mercado Pago:", mpData.status_detail);
      
      let errorMessage = "Boleto rejeitado pelo banco. ";
      
      switch (mpData.status_detail) {
        case "rejected_by_bank":
          errorMessage += "Verifique se sua conta Mercado Pago está habilitada para emitir boletos ou se há pendências cadastrais.";
          break;
        case "cc_rejected_insufficient_amount":
          errorMessage += "Valor insuficiente.";
          break;
        case "cc_rejected_high_risk":
          errorMessage += "Pagamento recusado por segurança.";
          break;
        default:
          errorMessage += `Motivo: ${mpData.status_detail || "não especificado"}`;
      }
      
      return new Response(
        JSON.stringify({ 
          error: errorMessage, 
          status: mpData.status,
          statusDetail: mpData.status_detail
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Extract boleto data from response
    const boletoData = {
      externalPaymentId: mpData.id?.toString(),
      barcode: mpData.barcode?.content || mpData.transaction_details?.barcode?.content,
      digitableLine: mpData.transaction_details?.digitable_line || mpData.barcode?.content,
      boletoUrl: mpData.transaction_details?.external_resource_url,
      expiresAt: expiresAt.toISOString(),
    };

    console.log("Extracted boleto data:", { orderId, has_url: Boolean(boletoData?.boletoUrl ?? boletoData?.boleto_url) });

    if (!boletoData.boletoUrl) {
      console.error("No boleto URL in response:", { id: mpData?.id, status: mpData?.status });
      return new Response(
        JSON.stringify({ 
          error: "Falha ao gerar boleto. Verifique as configurações do gateway de pagamento.",
          paymentStatus: mpData.status
        }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Save boleto payment record
    const { data: boletoPayment, error: boletoError } = await supabase
      .from("boleto_payments")
      .insert({
        order_id: orderId,
        store_owner_id: storeOwnerId,
        gateway: "mercadopago",
        external_payment_id: boletoData.externalPaymentId,
        amount: validAmount,
        status: "pending",
        barcode: boletoData.barcode,
        digitable_line: boletoData.digitableLine,
        boleto_url: boletoData.boletoUrl,
        expires_at: boletoData.expiresAt,
      })
      .select()
      .single();

    if (boletoError) {
      console.error("Boleto payment insert error:", boletoError);
      return new Response(
        JSON.stringify({ error: "Erro ao salvar pagamento do boleto" }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Update order with boleto info
    const { error: updateOrderError } = await supabase
      .from("orders")
      .update({
        boleto_payment_id: boletoPayment.id,
        boleto_payment_status: "pending",
        boleto_barcode: boletoData.barcode,
        boleto_digitable_line: boletoData.digitableLine,
        boleto_url: boletoData.boletoUrl,
        boleto_expires_at: boletoData.expiresAt,
      })
      .eq("id", orderId);

    if (updateOrderError) {
      console.error("Order update error:", updateOrderError);
    }

    console.log("Boleto generated successfully:", {
      boletoPaymentId: boletoPayment.id,
      orderId,
      amount: validAmount,
    });

    return new Response(
      JSON.stringify({
        success: true,
        boletoPaymentId: boletoPayment.id,
        barcode: boletoData.barcode,
        digitableLine: boletoData.digitableLine,
        boletoUrl: boletoData.boletoUrl,
        expiresAt: boletoData.expiresAt,
        amount: validAmount,
      }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (error) {
    console.error("Generate boleto error:", error);
    return new Response(
      JSON.stringify({ error: "Erro interno ao processar pagamento por boleto" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
