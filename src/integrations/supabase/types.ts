export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "13.0.5"
  }
  public: {
    Tables: {
      account_deletion_requests: {
        Row: {
          cancelled_at: string | null
          cancelled_by: string | null
          completed_at: string | null
          completed_by: string | null
          created_at: string
          details: string | null
          id: string
          ip_address: string | null
          merchant_id: string
          reason: string
          rejection_reason: string | null
          requested_at: string
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          ticket_id: string | null
          updated_at: string
          user_agent: string | null
        }
        ComputedFields: never
        Insert: {
          cancelled_at?: string | null
          cancelled_by?: string | null
          completed_at?: string | null
          completed_by?: string | null
          created_at?: string
          details?: string | null
          id?: string
          ip_address?: string | null
          merchant_id: string
          reason: string
          rejection_reason?: string | null
          requested_at?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          ticket_id?: string | null
          updated_at?: string
          user_agent?: string | null
        }
        Update: {
          cancelled_at?: string | null
          cancelled_by?: string | null
          completed_at?: string | null
          completed_by?: string | null
          created_at?: string
          details?: string | null
          id?: string
          ip_address?: string | null
          merchant_id?: string
          reason?: string
          rejection_reason?: string | null
          requested_at?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          ticket_id?: string | null
          updated_at?: string
          user_agent?: string | null
        }
        Relationships: []
      }
      admin_user_permissions: {
        Row: {
          created_at: string
          email: string
          full_name: string
          id: string
          is_active: boolean | null
          permissions: Json | null
          role: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
          full_name: string
          id?: string
          is_active?: boolean | null
          permissions?: Json | null
          role?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          email?: string
          full_name?: string
          id?: string
          is_active?: boolean | null
          permissions?: Json | null
          role?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      ai_media_generation_logs: {
        Row: {
          applied_at: string | null
          created_at: string
          discarded_at: string | null
          duration_ms: number | null
          error_message: string | null
          finished_at: string | null
          generation_id: string | null
          id: string
          image_count: number
          kind: string | null
          model_name: string | null
          normalized_sizes: Json | null
          origin: string
          output_desktop_url: string | null
          output_mobile_url: string | null
          output_url: string | null
          prompt_summary: string | null
          request_payload: NonNullable<Json>
          source_sizes: Json | null
          status: string
          store_id: string
          target_slot: string | null
          usage_payload: Json | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          applied_at?: string | null
          created_at?: string
          discarded_at?: string | null
          duration_ms?: number | null
          error_message?: string | null
          finished_at?: string | null
          generation_id?: string | null
          id?: string
          image_count?: number
          kind?: string | null
          model_name?: string | null
          normalized_sizes?: Json | null
          origin: string
          output_desktop_url?: string | null
          output_mobile_url?: string | null
          output_url?: string | null
          prompt_summary?: string | null
          request_payload?: NonNullable<Json>
          source_sizes?: Json | null
          status?: string
          store_id: string
          target_slot?: string | null
          usage_payload?: Json | null
          user_id: string
        }
        Update: {
          applied_at?: string | null
          created_at?: string
          discarded_at?: string | null
          duration_ms?: number | null
          error_message?: string | null
          finished_at?: string | null
          generation_id?: string | null
          id?: string
          image_count?: number
          kind?: string | null
          model_name?: string | null
          normalized_sizes?: Json | null
          origin?: string
          output_desktop_url?: string | null
          output_mobile_url?: string | null
          output_url?: string | null
          prompt_summary?: string | null
          request_payload?: NonNullable<Json>
          source_sizes?: Json | null
          status?: string
          store_id?: string
          target_slot?: string | null
          usage_payload?: Json | null
          user_id?: string
        }
        Relationships: []
      }
      ai_product_logs: {
        Row: {
          benefits: string | null
          category: string | null
          channel: string
          channel_variants: Json | null
          created_at: string
          description_generated: string | null
          differentiators: string | null
          error_message: string | null
          id: string
          materials: string | null
          product_id: string | null
          product_type: string | null
          status: string
          store_id: string
          target_audience: string | null
          title_generated: string | null
          tone: string
          usage_instructions: string | null
          user_id: string
          variations_info: string | null
          warranty_info: string | null
        }
        ComputedFields: never
        Insert: {
          benefits?: string | null
          category?: string | null
          channel: string
          channel_variants?: Json | null
          created_at?: string
          description_generated?: string | null
          differentiators?: string | null
          error_message?: string | null
          id?: string
          materials?: string | null
          product_id?: string | null
          product_type?: string | null
          status?: string
          store_id: string
          target_audience?: string | null
          title_generated?: string | null
          tone: string
          usage_instructions?: string | null
          user_id: string
          variations_info?: string | null
          warranty_info?: string | null
        }
        Update: {
          benefits?: string | null
          category?: string | null
          channel?: string
          channel_variants?: Json | null
          created_at?: string
          description_generated?: string | null
          differentiators?: string | null
          error_message?: string | null
          id?: string
          materials?: string | null
          product_id?: string | null
          product_type?: string | null
          status?: string
          store_id?: string
          target_audience?: string | null
          title_generated?: string | null
          tone?: string
          usage_instructions?: string | null
          user_id?: string
          variations_info?: string | null
          warranty_info?: string | null
        }
        Relationships: []
      }
      asaas_baas_ui_access: {
        Row: {
          charge_issue_enabled: boolean
          enabled: boolean
          notes: string | null
          store_id: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          charge_issue_enabled?: boolean
          enabled?: boolean
          notes?: string | null
          store_id: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          charge_issue_enabled?: boolean
          enabled?: boolean
          notes?: string | null
          store_id?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "asaas_baas_ui_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_baas_ui_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_baas_ui_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_baas_ui_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      asaas_charge_operations: {
        Row: {
          actor_id: string
          actor_role: string
          attempt_token: string
          charge_snapshot: NonNullable<Json>
          concluded_at: string | null
          created_at: string
          environment: string
          id: string
          kind: string
          order_id: string
          outcome_code: string | null
          payer_action_url: string | null
          reason: string | null
          send_started_at: string | null
          state: string
          store_asaas_account_id: string
          store_charge_id: string
          store_id: string
          updated_at: string
          value: number | null
        }
        ComputedFields: never
        Insert: {
          actor_id: string
          actor_role: string
          attempt_token?: string
          charge_snapshot: NonNullable<Json>
          concluded_at?: string | null
          created_at?: string
          environment: string
          id?: string
          kind: string
          order_id: string
          outcome_code?: string | null
          payer_action_url?: string | null
          reason?: string | null
          send_started_at?: string | null
          state: string
          store_asaas_account_id: string
          store_charge_id: string
          store_id: string
          updated_at?: string
          value?: number | null
        }
        Update: {
          actor_id?: string
          actor_role?: string
          attempt_token?: string
          charge_snapshot?: NonNullable<Json>
          concluded_at?: string | null
          created_at?: string
          environment?: string
          id?: string
          kind?: string
          order_id?: string
          outcome_code?: string | null
          payer_action_url?: string | null
          reason?: string | null
          send_started_at?: string | null
          state?: string
          store_asaas_account_id?: string
          store_charge_id?: string
          store_id?: string
          updated_at?: string
          value?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "asaas_charge_operations_store_charge_id_fkey"
            columns: ["store_charge_id"]
            isOneToOne: false
            referencedRelation: "store_charges"
            referencedColumns: ["id"]
          },
        ]
      }
      asaas_charge_send_authorizations: {
        Row: {
          actor_id: string
          attempt_token: string
          authorized_by: string
          consumed_at: string | null
          created_at: string
          due_date: string
          enabled: boolean
          environment: string
          expires_at: string
          external_reference: string
          id: string
          payload_hash: string
          store_asaas_account_id: string
          store_charge_id: string
          store_id: string
          value: number
        }
        ComputedFields: never
        Insert: {
          actor_id: string
          attempt_token: string
          authorized_by: string
          consumed_at?: string | null
          created_at?: string
          due_date: string
          enabled?: boolean
          environment: string
          expires_at: string
          external_reference: string
          id?: string
          payload_hash: string
          store_asaas_account_id: string
          store_charge_id: string
          store_id: string
          value: number
        }
        Update: {
          actor_id?: string
          attempt_token?: string
          authorized_by?: string
          consumed_at?: string | null
          created_at?: string
          due_date?: string
          enabled?: boolean
          environment?: string
          expires_at?: string
          external_reference?: string
          id?: string
          payload_hash?: string
          store_asaas_account_id?: string
          store_charge_id?: string
          store_id?: string
          value?: number
        }
        Relationships: [
          {
            foreignKeyName: "asaas_charge_send_auth_account_fkey"
            columns: ["store_asaas_account_id", "store_id", "environment"]
            isOneToOne: false
            referencedRelation: "store_asaas_accounts"
            referencedColumns: ["id", "store_id", "environment"]
          },
          {
            foreignKeyName: "asaas_charge_send_authorizations_store_charge_id_fkey"
            columns: ["store_charge_id"]
            isOneToOne: false
            referencedRelation: "store_charges"
            referencedColumns: ["id"]
          },
        ]
      }
      asaas_customer_send_authorizations: {
        Row: {
          actor_id: string
          attempt_token: string
          authorized_by: string
          consumed_at: string | null
          cpf_cnpj_normalized: string
          created_at: string
          enabled: boolean
          environment: string
          expires_at: string
          external_reference: string
          id: string
          payload_hash: string
          store_asaas_account_id: string
          store_asaas_customer_id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          actor_id: string
          attempt_token: string
          authorized_by: string
          consumed_at?: string | null
          cpf_cnpj_normalized: string
          created_at?: string
          enabled?: boolean
          environment: string
          expires_at: string
          external_reference: string
          id?: string
          payload_hash: string
          store_asaas_account_id: string
          store_asaas_customer_id: string
          store_id: string
        }
        Update: {
          actor_id?: string
          attempt_token?: string
          authorized_by?: string
          consumed_at?: string | null
          cpf_cnpj_normalized?: string
          created_at?: string
          enabled?: boolean
          environment?: string
          expires_at?: string
          external_reference?: string
          id?: string
          payload_hash?: string
          store_asaas_account_id?: string
          store_asaas_customer_id?: string
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "asaas_customer_send_auth_account_fkey"
            columns: ["store_asaas_account_id", "store_id", "environment"]
            isOneToOne: false
            referencedRelation: "store_asaas_accounts"
            referencedColumns: ["id", "store_id", "environment"]
          },
          {
            foreignKeyName: "asaas_customer_send_authorizations_store_asaas_customer_id_fkey"
            columns: ["store_asaas_customer_id"]
            isOneToOne: false
            referencedRelation: "store_asaas_customers"
            referencedColumns: ["id"]
          },
        ]
      }
      asaas_financial_webhook_events: {
        Row: {
          asaas_account_id: string
          attempts: number
          charge_id: string | null
          conflict_count: number
          environment: string
          event_created_at: string | null
          event_id: string
          event_type: string
          id: string
          last_conflict_at: string | null
          next_attempt_at: string | null
          outcome_code: string | null
          payload_hash: string
          payload_sanitized: NonNullable<Json>
          payment_id: string | null
          processed_at: string | null
          processing_status: string
          provider: string
          received_at: string
          store_asaas_account_id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          asaas_account_id: string
          attempts?: number
          charge_id?: string | null
          conflict_count?: number
          environment: string
          event_created_at?: string | null
          event_id: string
          event_type: string
          id?: string
          last_conflict_at?: string | null
          next_attempt_at?: string | null
          outcome_code?: string | null
          payload_hash: string
          payload_sanitized: NonNullable<Json>
          payment_id?: string | null
          processed_at?: string | null
          processing_status?: string
          provider?: string
          received_at?: string
          store_asaas_account_id: string
          store_id: string
        }
        Update: {
          asaas_account_id?: string
          attempts?: number
          charge_id?: string | null
          conflict_count?: number
          environment?: string
          event_created_at?: string | null
          event_id?: string
          event_type?: string
          id?: string
          last_conflict_at?: string | null
          next_attempt_at?: string | null
          outcome_code?: string | null
          payload_hash?: string
          payload_sanitized?: NonNullable<Json>
          payment_id?: string | null
          processed_at?: string | null
          processing_status?: string
          provider?: string
          received_at?: string
          store_asaas_account_id?: string
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "asaas_financial_webhook_events_account_tenant_fkey"
            columns: ["store_asaas_account_id", "store_id", "environment"]
            isOneToOne: false
            referencedRelation: "store_asaas_accounts"
            referencedColumns: ["id", "store_id", "environment"]
          },
          {
            foreignKeyName: "asaas_financial_webhook_events_charge_id_fkey"
            columns: ["charge_id"]
            isOneToOne: false
            referencedRelation: "store_charges"
            referencedColumns: ["id"]
          },
        ]
      }
      asaas_order_payer_associations: {
        Row: {
          authorized_by: string
          created_at: string
          environment: string
          id: string
          order_id: string
          store_asaas_account_id: string
          store_asaas_customer_id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          authorized_by: string
          created_at?: string
          environment: string
          id?: string
          order_id: string
          store_asaas_account_id: string
          store_asaas_customer_id: string
          store_id: string
        }
        Update: {
          authorized_by?: string
          created_at?: string
          environment?: string
          id?: string
          order_id?: string
          store_asaas_account_id?: string
          store_asaas_customer_id?: string
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "asaas_order_payer_associations_order_fkey"
            columns: ["order_id", "store_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id", "store_owner_id"]
          },
          {
            foreignKeyName: "asaas_order_payer_associations_payer_fkey"
            columns: [
              "store_asaas_customer_id",
              "store_id",
              "environment",
              "store_asaas_account_id",
            ]
            isOneToOne: false
            referencedRelation: "store_asaas_customers"
            referencedColumns: [
              "id",
              "store_id",
              "environment",
              "store_asaas_account_id",
            ]
          },
        ]
      }
      asaas_subaccount_creation_authorizations: {
        Row: {
          actor_id: string
          attempt_token: string
          authorized_by: string
          consumed_at: string | null
          created_at: string
          enabled: boolean
          expires_at: string
          id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          actor_id: string
          attempt_token?: string
          authorized_by: string
          consumed_at?: string | null
          created_at?: string
          enabled?: boolean
          expires_at: string
          id?: string
          store_id: string
        }
        Update: {
          actor_id?: string
          attempt_token?: string
          authorized_by?: string
          consumed_at?: string | null
          created_at?: string
          enabled?: boolean
          expires_at?: string
          id?: string
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "asaas_subaccount_creation_authorizations_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_subaccount_creation_authorizations_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_subaccount_creation_authorizations_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_subaccount_creation_authorizations_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      asaas_webhook_events: {
        Row: {
          account_id: string | null
          charge_id: string | null
          error_code: string | null
          event_id: string
          event_type: string
          id: string
          payload_sanitized: Json | null
          processed_at: string | null
          processing_status: string
          received_at: string
          store_id: string | null
        }
        ComputedFields: never
        Insert: {
          account_id?: string | null
          charge_id?: string | null
          error_code?: string | null
          event_id: string
          event_type: string
          id?: string
          payload_sanitized?: Json | null
          processed_at?: string | null
          processing_status?: string
          received_at?: string
          store_id?: string | null
        }
        Update: {
          account_id?: string | null
          charge_id?: string | null
          error_code?: string | null
          event_id?: string
          event_type?: string
          id?: string
          payload_sanitized?: Json | null
          processed_at?: string | null
          processing_status?: string
          received_at?: string
          store_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "asaas_webhook_events_charge_id_fkey"
            columns: ["charge_id"]
            isOneToOne: false
            referencedRelation: "store_charges"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_webhook_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_webhook_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_webhook_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "asaas_webhook_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      audit_logs: {
        Row: {
          action: string
          created_at: string
          entity_id: string | null
          entity_type: string
          id: string
          ip_address: string | null
          metadata: Json | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          created_at?: string
          entity_id?: string | null
          entity_type: string
          id?: string
          ip_address?: string | null
          metadata?: Json | null
          user_id?: string | null
        }
        Update: {
          action?: string
          created_at?: string
          entity_id?: string | null
          entity_type?: string
          id?: string
          ip_address?: string | null
          metadata?: Json | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "audit_logs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_logs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_logs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_logs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      billing_alert_settings: {
        Row: {
          created_at: string
          description: string | null
          id: string
          setting_key: string
          setting_value: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          id?: string
          setting_key: string
          setting_value: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          id?: string
          setting_key?: string
          setting_value?: string
          updated_at?: string
        }
        Relationships: []
      }
      boleto_payments: {
        Row: {
          amount: number
          barcode: string | null
          boleto_url: string | null
          created_at: string
          digitable_line: string | null
          expires_at: string | null
          external_payment_id: string | null
          gateway: string
          id: string
          order_id: string
          paid_at: string | null
          status: string
          store_owner_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          barcode?: string | null
          boleto_url?: string | null
          created_at?: string
          digitable_line?: string | null
          expires_at?: string | null
          external_payment_id?: string | null
          gateway?: string
          id?: string
          order_id: string
          paid_at?: string | null
          status?: string
          store_owner_id: string
          updated_at?: string
        }
        Update: {
          amount?: number
          barcode?: string | null
          boleto_url?: string | null
          created_at?: string
          digitable_line?: string | null
          expires_at?: string | null
          external_payment_id?: string | null
          gateway?: string
          id?: string
          order_id?: string
          paid_at?: string | null
          status?: string
          store_owner_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "boleto_payments_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_account_owned_stores: {
        Row: {
          brand_account_id: string
          created_at: string
          created_by: string | null
          id: string
          link_origin: string | null
          slot: number
          store_profile_id: string
          store_role: string
        }
        ComputedFields: never
        Insert: {
          brand_account_id: string
          created_at?: string
          created_by?: string | null
          id?: string
          link_origin?: string | null
          slot: number
          store_profile_id: string
          store_role: string
        }
        Update: {
          brand_account_id?: string
          created_at?: string
          created_by?: string | null
          id?: string
          link_origin?: string | null
          slot?: number
          store_profile_id?: string
          store_role?: string
        }
        Relationships: [
          {
            foreignKeyName: "brand_account_owned_stores_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_account_owned_stores_store_profile_id_fkey"
            columns: ["store_profile_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_account_owned_stores_store_profile_id_fkey"
            columns: ["store_profile_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_account_owned_stores_store_profile_id_fkey"
            columns: ["store_profile_id"]
            isOneToOne: true
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_account_owned_stores_store_profile_id_fkey"
            columns: ["store_profile_id"]
            isOneToOne: true
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_accounts: {
        Row: {
          created_at: string
          display_name: string
          id: string
          owner_profile_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_name: string
          id?: string
          owner_profile_id?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_name?: string
          id?: string
          owner_profile_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "brand_accounts_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_accounts_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_accounts_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_accounts_owner_profile_id_fkey"
            columns: ["owner_profile_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_network_report_runs: {
        Row: {
          brand_account_id: string
          brand_display_name_snapshot: string | null
          created_at: string
          email_queue_id: string | null
          failure_reason: string | null
          generated_at: string | null
          id: string
          idempotency_key: string | null
          metrics_snapshot: Json | null
          period_end: string
          period_start: string
          provider_message_id: string | null
          recipient_email_snapshot: string | null
          recipient_profile_id: string | null
          send_attempts: number
          sent_at: string | null
          skip_reason: string | null
          status: string
          subject_snapshot: string | null
          templates_snapshot: Json | null
          timezone: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          brand_account_id: string
          brand_display_name_snapshot?: string | null
          created_at?: string
          email_queue_id?: string | null
          failure_reason?: string | null
          generated_at?: string | null
          id?: string
          idempotency_key?: never
          metrics_snapshot?: Json | null
          period_end: string
          period_start: string
          provider_message_id?: string | null
          recipient_email_snapshot?: string | null
          recipient_profile_id?: string | null
          send_attempts?: number
          sent_at?: string | null
          skip_reason?: string | null
          status: string
          subject_snapshot?: string | null
          templates_snapshot?: Json | null
          timezone?: string
          updated_at?: string
        }
        Update: {
          brand_account_id?: string
          brand_display_name_snapshot?: string | null
          created_at?: string
          email_queue_id?: string | null
          failure_reason?: string | null
          generated_at?: string | null
          id?: string
          idempotency_key?: never
          metrics_snapshot?: Json | null
          period_end?: string
          period_start?: string
          provider_message_id?: string | null
          recipient_email_snapshot?: string | null
          recipient_profile_id?: string | null
          send_attempts?: number
          sent_at?: string | null
          skip_reason?: string | null
          status?: string
          subject_snapshot?: string | null
          templates_snapshot?: Json | null
          timezone?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "brand_network_report_runs_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_report_logs: {
        Row: {
          accounts_snapshot: number | null
          clicks_snapshot: number | null
          conversion_snapshot: number | null
          email_sent_to: string
          id: string
          report_month: string
          report_type: string
          sent_at: string
          template_id: string
        }
        ComputedFields: never
        Insert: {
          accounts_snapshot?: number | null
          clicks_snapshot?: number | null
          conversion_snapshot?: number | null
          email_sent_to: string
          id?: string
          report_month: string
          report_type?: string
          sent_at?: string
          template_id: string
        }
        Update: {
          accounts_snapshot?: number | null
          clicks_snapshot?: number | null
          conversion_snapshot?: number | null
          email_sent_to?: string
          id?: string
          report_month?: string
          report_type?: string
          sent_at?: string
          template_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "brand_report_logs_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_template_categories: {
        Row: {
          created_at: string
          display_order: number | null
          id: string
          is_active: boolean | null
          name: string
          slug: string
          template_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_order?: number | null
          id?: string
          is_active?: boolean | null
          name: string
          slug: string
          template_id: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_order?: number | null
          id?: string
          is_active?: boolean | null
          name?: string
          slug?: string
          template_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "brand_template_categories_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_template_pages: {
        Row: {
          content: string | null
          created_at: string
          display_order: number | null
          id: string
          is_active: boolean | null
          slug: string
          template_id: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          content?: string | null
          created_at?: string
          display_order?: number | null
          id?: string
          is_active?: boolean | null
          slug: string
          template_id: string
          title: string
          updated_at?: string
        }
        Update: {
          content?: string | null
          created_at?: string
          display_order?: number | null
          id?: string
          is_active?: boolean | null
          slug?: string
          template_id?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "brand_template_pages_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_template_products: {
        Row: {
          brand_name: string | null
          category: string | null
          created_at: string
          description: string | null
          display_order: number | null
          height: number | null
          id: string
          images: string[] | null
          is_active: boolean | null
          is_featured: boolean | null
          is_new: boolean | null
          length: number | null
          name: string
          price: number
          promotional_price: number | null
          shipping_weight: number | null
          sku: string | null
          template_id: string
          updated_at: string
          variations: Json | null
          weight: number | null
          width: number | null
        }
        ComputedFields: never
        Insert: {
          brand_name?: string | null
          category?: string | null
          created_at?: string
          description?: string | null
          display_order?: number | null
          height?: number | null
          id?: string
          images?: string[] | null
          is_active?: boolean | null
          is_featured?: boolean | null
          is_new?: boolean | null
          length?: number | null
          name: string
          price?: number
          promotional_price?: number | null
          shipping_weight?: number | null
          sku?: string | null
          template_id: string
          updated_at?: string
          variations?: Json | null
          weight?: number | null
          width?: number | null
        }
        Update: {
          brand_name?: string | null
          category?: string | null
          created_at?: string
          description?: string | null
          display_order?: number | null
          height?: number | null
          id?: string
          images?: string[] | null
          is_active?: boolean | null
          is_featured?: boolean | null
          is_new?: boolean | null
          length?: number | null
          name?: string
          price?: number
          promotional_price?: number | null
          shipping_weight?: number | null
          sku?: string | null
          template_id?: string
          updated_at?: string
          variations?: Json | null
          weight?: number | null
          width?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "brand_template_products_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      brand_templates: {
        Row: {
          about_us_text: string | null
          about_us_title: string | null
          banner_desktop_urls: Json | null
          banner_mobile_urls: Json | null
          banner_rect_1_url: string | null
          banner_rect_2_url: string | null
          brand_account_id: string | null
          button_bg_color: string | null
          button_text_color: string | null
          content_banner_enabled: boolean | null
          content_banner_image_url: string | null
          content_banner_subtitle: string | null
          content_banner_subtitle_color: string | null
          content_banner_title: string | null
          content_banner_title_color: string | null
          content_banner_url: string | null
          content_banners: Json | null
          created_at: string
          description: string | null
          facebook_url: string | null
          font_family: string | null
          footer_bg_color: string | null
          footer_text_color: string | null
          header_logo_position: string | null
          home_video_description: string | null
          home_video_enabled: boolean | null
          home_video_id: string | null
          home_video_provider: string | null
          home_video_title: string | null
          home_video_url_original: string | null
          id: string
          instagram_url: string | null
          is_link_active: boolean
          link_clicks: number
          link_created_at: string | null
          logo_url: string | null
          main_banner_content: Json | null
          max_products: number
          minibanner_1_img2_url: string | null
          minibanner_2_img2_url: string | null
          name: string
          paid_conversions: number
          price_color: string | null
          primary_color: string | null
          products_count: number
          return_policy_text: string | null
          reviews_section_title: string | null
          secondary_color: string | null
          selected_benefit_banners: Json | null
          show_whatsapp_button: boolean | null
          signups_started: number
          source_profile_id: string | null
          status: Database["public"]["Enums"]["brand_template_status"]
          store_layout: string | null
          store_model: string | null
          store_name: string | null
          stores_created: number
          template_slug: string | null
          title_color: string | null
          topbar_bg_color: string | null
          topbar_enabled: boolean | null
          topbar_link_target: string | null
          topbar_link_type: string | null
          topbar_text: string | null
          topbar_text_color: string | null
          updated_at: string
          whatsapp_number: string | null
          x_url: string | null
          youtube_url: string | null
        }
        ComputedFields: never
        Insert: {
          about_us_text?: string | null
          about_us_title?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          brand_account_id?: string | null
          button_bg_color?: string | null
          button_text_color?: string | null
          content_banner_enabled?: boolean | null
          content_banner_image_url?: string | null
          content_banner_subtitle?: string | null
          content_banner_subtitle_color?: string | null
          content_banner_title?: string | null
          content_banner_title_color?: string | null
          content_banner_url?: string | null
          content_banners?: Json | null
          created_at?: string
          description?: string | null
          facebook_url?: string | null
          font_family?: string | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_provider?: string | null
          home_video_title?: string | null
          home_video_url_original?: string | null
          id?: string
          instagram_url?: string | null
          is_link_active?: boolean
          link_clicks?: number
          link_created_at?: string | null
          logo_url?: string | null
          main_banner_content?: Json | null
          max_products?: number
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          name: string
          paid_conversions?: number
          price_color?: string | null
          primary_color?: string | null
          products_count?: number
          return_policy_text?: string | null
          reviews_section_title?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          show_whatsapp_button?: boolean | null
          signups_started?: number
          source_profile_id?: string | null
          status?: Database["public"]["Enums"]["brand_template_status"]
          store_layout?: string | null
          store_model?: string | null
          store_name?: string | null
          stores_created?: number
          template_slug?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          updated_at?: string
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Update: {
          about_us_text?: string | null
          about_us_title?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          brand_account_id?: string | null
          button_bg_color?: string | null
          button_text_color?: string | null
          content_banner_enabled?: boolean | null
          content_banner_image_url?: string | null
          content_banner_subtitle?: string | null
          content_banner_subtitle_color?: string | null
          content_banner_title?: string | null
          content_banner_title_color?: string | null
          content_banner_url?: string | null
          content_banners?: Json | null
          created_at?: string
          description?: string | null
          facebook_url?: string | null
          font_family?: string | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_provider?: string | null
          home_video_title?: string | null
          home_video_url_original?: string | null
          id?: string
          instagram_url?: string | null
          is_link_active?: boolean
          link_clicks?: number
          link_created_at?: string | null
          logo_url?: string | null
          main_banner_content?: Json | null
          max_products?: number
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          name?: string
          paid_conversions?: number
          price_color?: string | null
          primary_color?: string | null
          products_count?: number
          return_policy_text?: string | null
          reviews_section_title?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          show_whatsapp_button?: boolean | null
          signups_started?: number
          source_profile_id?: string | null
          status?: Database["public"]["Enums"]["brand_template_status"]
          store_layout?: string | null
          store_model?: string | null
          store_name?: string | null
          stores_created?: number
          template_slug?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          updated_at?: string
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "brand_templates_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_templates_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_templates_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_templates_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "brand_templates_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      catalog_editorial_access: {
        Row: {
          changed_at: string
          changed_by: string | null
          enabled: boolean
          store_id: string
        }
        ComputedFields: never
        Insert: {
          changed_at?: string
          changed_by?: string | null
          enabled?: boolean
          store_id: string
        }
        Update: {
          changed_at?: string
          changed_by?: string | null
          enabled?: boolean
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "catalog_editorial_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_editorial_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_editorial_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_editorial_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      catalog_editorial_drafts: {
        Row: {
          config: Json | null
          created_at: string
          draft_revision: number
          draft_updated_at: string | null
          pending_draft_revision: number | null
          pending_preview_id: string | null
          pending_preview_path: string | null
          pending_publication_baseline: Json | null
          pending_source_revision: number | null
          pending_started_at: string | null
          preview_draft_revision: number | null
          preview_generated_at: string | null
          preview_id: string | null
          preview_page_count: number | null
          preview_path: string | null
          preview_publication_baseline: Json | null
          preview_source_revision: number | null
          schema_version: number
          source_revision: number
          store_id: string
        }
        ComputedFields: never
        Insert: {
          config?: Json | null
          created_at?: string
          draft_revision?: number
          draft_updated_at?: string | null
          pending_draft_revision?: number | null
          pending_preview_id?: string | null
          pending_preview_path?: string | null
          pending_publication_baseline?: Json | null
          pending_source_revision?: number | null
          pending_started_at?: string | null
          preview_draft_revision?: number | null
          preview_generated_at?: string | null
          preview_id?: string | null
          preview_page_count?: number | null
          preview_path?: string | null
          preview_publication_baseline?: Json | null
          preview_source_revision?: number | null
          schema_version?: number
          source_revision?: number
          store_id: string
        }
        Update: {
          config?: Json | null
          created_at?: string
          draft_revision?: number
          draft_updated_at?: string | null
          pending_draft_revision?: number | null
          pending_preview_id?: string | null
          pending_preview_path?: string | null
          pending_publication_baseline?: Json | null
          pending_source_revision?: number | null
          pending_started_at?: string | null
          preview_draft_revision?: number | null
          preview_generated_at?: string | null
          preview_id?: string | null
          preview_page_count?: number | null
          preview_path?: string | null
          preview_publication_baseline?: Json | null
          preview_source_revision?: number | null
          schema_version?: number
          source_revision?: number
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "catalog_editorial_drafts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_editorial_drafts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_editorial_drafts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_editorial_drafts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      catalog_pdf_clicks: {
        Row: {
          created_at: string
          id: string
          origin: string
          product_id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          origin?: string
          product_id: string
          store_id: string
        }
        Update: {
          created_at?: string
          id?: string
          origin?: string
          product_id?: string
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "catalog_pdf_clicks_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_pdf_clicks_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      catalog_publications: {
        Row: {
          catalog_kind: string
          created_at: string
          created_by: string | null
          expected_updated_at: string | null
          id: string
          idempotency_key: string | null
          metadata: NonNullable<Json>
          previous_path: string | null
          previous_updated_at: string | null
          previous_url: string | null
          public_url: string | null
          published_at: string | null
          status: string
          storage_path: string | null
          store_id: string
        }
        ComputedFields: never
        Insert: {
          catalog_kind: string
          created_at?: string
          created_by?: string | null
          expected_updated_at?: string | null
          id?: string
          idempotency_key?: string | null
          metadata?: NonNullable<Json>
          previous_path?: string | null
          previous_updated_at?: string | null
          previous_url?: string | null
          public_url?: string | null
          published_at?: string | null
          status: string
          storage_path?: string | null
          store_id: string
        }
        Update: {
          catalog_kind?: string
          created_at?: string
          created_by?: string | null
          expected_updated_at?: string | null
          id?: string
          idempotency_key?: string | null
          metadata?: NonNullable<Json>
          previous_path?: string | null
          previous_updated_at?: string | null
          previous_url?: string | null
          public_url?: string | null
          published_at?: string | null
          status?: string
          storage_path?: string | null
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "catalog_publications_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_publications_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_publications_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "catalog_publications_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      checkout_payment_attempts: {
        Row: {
          created_at: string
          customer_id: string | null
          expires_at: string
          external_payment_id: string | null
          gateway: string | null
          id: string
          intent: Json | null
          order_id: string | null
          pix_expires_at: string | null
          qr_code: string | null
          qr_code_base64: string | null
          state: string
          store_owner_id: string
          token_hash: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_id?: string | null
          expires_at?: string
          external_payment_id?: string | null
          gateway?: string | null
          id?: string
          intent?: Json | null
          order_id?: string | null
          pix_expires_at?: string | null
          qr_code?: string | null
          qr_code_base64?: string | null
          state?: string
          store_owner_id: string
          token_hash: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_id?: string | null
          expires_at?: string
          external_payment_id?: string | null
          gateway?: string | null
          id?: string
          intent?: Json | null
          order_id?: string | null
          pix_expires_at?: string | null
          qr_code?: string | null
          qr_code_base64?: string | null
          state?: string
          store_owner_id?: string
          token_hash?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "checkout_payment_attempts_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: true
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkout_payment_attempts_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkout_payment_attempts_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkout_payment_attempts_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkout_payment_attempts_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      cms_banners: {
        Row: {
          banner_key: string
          created_at: string
          description: string | null
          display_order: number
          id: string
          is_active: boolean
          media_id: string | null
          media_type: string | null
          media_url: string | null
          name: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          banner_key: string
          created_at?: string
          description?: string | null
          display_order?: number
          id?: string
          is_active?: boolean
          media_id?: string | null
          media_type?: string | null
          media_url?: string | null
          name: string
          updated_at?: string
        }
        Update: {
          banner_key?: string
          created_at?: string
          description?: string | null
          display_order?: number
          id?: string
          is_active?: boolean
          media_id?: string | null
          media_type?: string | null
          media_url?: string | null
          name?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "cms_banners_media_id_fkey"
            columns: ["media_id"]
            isOneToOne: false
            referencedRelation: "media_files"
            referencedColumns: ["id"]
          },
        ]
      }
      cms_billing_alerts: {
        Row: {
          alert_key: string
          created_at: string
          cta_text: string
          cta_url: string
          id: string
          is_active: boolean
          message: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          alert_key: string
          created_at?: string
          cta_text: string
          cta_url?: string
          id?: string
          is_active?: boolean
          message: string
          title: string
          updated_at?: string
        }
        Update: {
          alert_key?: string
          created_at?: string
          cta_text?: string
          cta_url?: string
          id?: string
          is_active?: boolean
          message?: string
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      cms_landing_content: {
        Row: {
          content: NonNullable<Json>
          created_at: string
          id: string
          is_active: boolean | null
          section_key: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          content?: NonNullable<Json>
          created_at?: string
          id?: string
          is_active?: boolean | null
          section_key: string
          updated_at?: string
        }
        Update: {
          content?: NonNullable<Json>
          created_at?: string
          id?: string
          is_active?: boolean | null
          section_key?: string
          updated_at?: string
        }
        Relationships: []
      }
      contact_submissions: {
        Row: {
          company: string | null
          contact_type: string
          cpf_cnpj: string | null
          created_at: string
          email: string
          id: string
          ip_address: string | null
          message: string
          name: string
          problem_type: string | null
          status: string
          store_url: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          company?: string | null
          contact_type: string
          cpf_cnpj?: string | null
          created_at?: string
          email: string
          id?: string
          ip_address?: string | null
          message: string
          name: string
          problem_type?: string | null
          status?: string
          store_url?: string | null
          updated_at?: string
        }
        Update: {
          company?: string | null
          contact_type?: string
          cpf_cnpj?: string | null
          created_at?: string
          email?: string
          id?: string
          ip_address?: string | null
          message?: string
          name?: string
          problem_type?: string | null
          status?: string
          store_url?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      correios_settings: {
        Row: {
          contract_code: string | null
          contract_password: string | null
          created_at: string
          id: string
          is_active: boolean
          origin_zipcode: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          contract_code?: string | null
          contract_password?: string | null
          created_at?: string
          id?: string
          is_active?: boolean
          origin_zipcode: string
          updated_at?: string
          user_id: string
        }
        Update: {
          contract_code?: string | null
          contract_password?: string | null
          created_at?: string
          id?: string
          is_active?: boolean
          origin_zipcode?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      coupon_usage: {
        Row: {
          coupon_id: string
          customer_email: string
          id: string
          order_id: string | null
          used_at: string
        }
        ComputedFields: never
        Insert: {
          coupon_id: string
          customer_email: string
          id?: string
          order_id?: string | null
          used_at?: string
        }
        Update: {
          coupon_id?: string
          customer_email?: string
          id?: string
          order_id?: string | null
          used_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "coupon_usage_coupon_id_fkey"
            columns: ["coupon_id"]
            isOneToOne: false
            referencedRelation: "coupons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "coupon_usage_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      coupons: {
        Row: {
          code: string
          created_at: string
          discount_type: string
          discount_value: number
          id: string
          is_active: boolean
          min_order_value: number | null
          single_use: boolean
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          discount_type: string
          discount_value: number
          id?: string
          is_active?: boolean
          min_order_value?: number | null
          single_use?: boolean
          updated_at?: string
          user_id: string
        }
        Update: {
          code?: string
          created_at?: string
          discount_type?: string
          discount_value?: number
          id?: string
          is_active?: boolean
          min_order_value?: number | null
          single_use?: boolean
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      custom_domain_platform_config: {
        Row: {
          challenge_ttl_hours: number
          cloudflare_deletes_enabled: boolean
          cloudflare_writes_enabled: boolean
          dns_strategy: string
          domain_purchase_url: string | null
          feature_enabled: boolean
          id: boolean
          infrastructure_provider: string | null
          ingress_hostname: string | null
          ingress_ips: string[]
          ingress_ready: boolean
          protected_external_hostname_ids: string[]
          revalidation_failure_threshold: number
          root_record_type: string
          root_record_value: string | null
          txt_host_prefix: string
          txt_value_prefix: string
          updated_at: string
          www_record_type: string
          www_record_value: string | null
        }
        ComputedFields: never
        Insert: {
          challenge_ttl_hours?: number
          cloudflare_deletes_enabled?: boolean
          cloudflare_writes_enabled?: boolean
          dns_strategy?: string
          domain_purchase_url?: string | null
          feature_enabled?: boolean
          id?: boolean
          infrastructure_provider?: string | null
          ingress_hostname?: string | null
          ingress_ips?: string[]
          ingress_ready?: boolean
          protected_external_hostname_ids?: string[]
          revalidation_failure_threshold?: number
          root_record_type?: string
          root_record_value?: string | null
          txt_host_prefix?: string
          txt_value_prefix?: string
          updated_at?: string
          www_record_type?: string
          www_record_value?: string | null
        }
        Update: {
          challenge_ttl_hours?: number
          cloudflare_deletes_enabled?: boolean
          cloudflare_writes_enabled?: boolean
          dns_strategy?: string
          domain_purchase_url?: string | null
          feature_enabled?: boolean
          id?: boolean
          infrastructure_provider?: string | null
          ingress_hostname?: string | null
          ingress_ips?: string[]
          ingress_ready?: boolean
          protected_external_hostname_ids?: string[]
          revalidation_failure_threshold?: number
          root_record_type?: string
          root_record_value?: string | null
          txt_host_prefix?: string
          txt_value_prefix?: string
          updated_at?: string
          www_record_type?: string
          www_record_value?: string | null
        }
        Relationships: []
      }
      custom_domain_v2_access: {
        Row: {
          enabled: boolean
          pilot_hostname: string | null
          store_id: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          enabled?: boolean
          pilot_hostname?: string | null
          store_id: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          enabled?: boolean
          pilot_hostname?: string | null
          store_id?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "custom_domain_v2_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "custom_domain_v2_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "custom_domain_v2_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "custom_domain_v2_access_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_addresses: {
        Row: {
          address_type: string | null
          cep: string
          city: string
          complement: string | null
          created_at: string
          customer_id: string
          id: string
          is_default: boolean | null
          neighborhood: string
          number: string
          recipient_name: string
          state: string
          store_owner_id: string | null
          street: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address_type?: string | null
          cep: string
          city: string
          complement?: string | null
          created_at?: string
          customer_id: string
          id?: string
          is_default?: boolean | null
          neighborhood: string
          number: string
          recipient_name: string
          state: string
          store_owner_id?: string | null
          street: string
          updated_at?: string
        }
        Update: {
          address_type?: string | null
          cep?: string
          city?: string
          complement?: string | null
          created_at?: string
          customer_id?: string
          id?: string
          is_default?: boolean | null
          neighborhood?: string
          number?: string
          recipient_name?: string
          state?: string
          store_owner_id?: string | null
          street?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_addresses_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_favorites: {
        Row: {
          created_at: string
          customer_id: string
          id: string
          product_id: string
          store_owner_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_id: string
          id?: string
          product_id: string
          store_owner_id: string
        }
        Update: {
          created_at?: string
          customer_id?: string
          id?: string
          product_id?: string
          store_owner_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_favorites_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_favorites_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_group_assignments: {
        Row: {
          created_at: string
          customer_id: string
          group_id: string
          id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_id: string
          group_id: string
          id?: string
        }
        Update: {
          created_at?: string
          customer_id?: string
          group_id?: string
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "customer_group_assignments_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "customer_group_assignments_group_id_fkey"
            columns: ["group_id"]
            isOneToOne: false
            referencedRelation: "customer_groups"
            referencedColumns: ["id"]
          },
        ]
      }
      customer_groups: {
        Row: {
          created_at: string
          id: string
          name: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          name: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          name?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      customer_profiles: {
        Row: {
          birth_date: string | null
          cpf: string | null
          cpf_normalized: string | null
          created_at: string
          email: string | null
          email_normalized: string | null
          full_name: string
          gender: string | null
          home_phone: string | null
          id: string
          is_guest_record: boolean
          person_type: string | null
          phone: string | null
          phone_normalized: string | null
          receive_promotions: boolean | null
          registered_store_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          birth_date?: string | null
          cpf?: string | null
          cpf_normalized?: never
          created_at?: string
          email?: string | null
          email_normalized?: never
          full_name: string
          gender?: string | null
          home_phone?: string | null
          id?: string
          is_guest_record?: boolean
          person_type?: string | null
          phone?: string | null
          phone_normalized?: never
          receive_promotions?: boolean | null
          registered_store_id?: string | null
          updated_at?: string
        }
        Update: {
          birth_date?: string | null
          cpf?: string | null
          cpf_normalized?: never
          created_at?: string
          email?: string | null
          email_normalized?: never
          full_name?: string
          gender?: string | null
          home_phone?: string | null
          id?: string
          is_guest_record?: boolean
          person_type?: string | null
          phone?: string | null
          phone_normalized?: never
          receive_promotions?: boolean | null
          registered_store_id?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      data_exports: {
        Row: {
          completed_at: string | null
          created_at: string
          download_count: number
          error_message: string | null
          expires_at: string | null
          file_path: string | null
          file_size: number | null
          format: string
          id: string
          include_audit: boolean
          include_cadastral: boolean
          include_consents: boolean
          include_financial: boolean
          last_downloaded_at: string | null
          merchant_id: string
          requested_by: string
          status: string
        }
        ComputedFields: never
        Insert: {
          completed_at?: string | null
          created_at?: string
          download_count?: number
          error_message?: string | null
          expires_at?: string | null
          file_path?: string | null
          file_size?: number | null
          format?: string
          id?: string
          include_audit?: boolean
          include_cadastral?: boolean
          include_consents?: boolean
          include_financial?: boolean
          last_downloaded_at?: string | null
          merchant_id: string
          requested_by: string
          status?: string
        }
        Update: {
          completed_at?: string | null
          created_at?: string
          download_count?: number
          error_message?: string | null
          expires_at?: string | null
          file_path?: string | null
          file_size?: number | null
          format?: string
          id?: string
          include_audit?: boolean
          include_cadastral?: boolean
          include_consents?: boolean
          include_financial?: boolean
          last_downloaded_at?: string | null
          merchant_id?: string
          requested_by?: string
          status?: string
        }
        Relationships: []
      }
      domain_provider_tutorials: {
        Row: {
          created_at: string
          display_order: number
          id: string
          is_active: boolean
          provider_name: string
          provider_slug: string
          tutorial_content: NonNullable<Json>
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_order?: number
          id?: string
          is_active?: boolean
          provider_name: string
          provider_slug: string
          tutorial_content?: NonNullable<Json>
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_order?: number
          id?: string
          is_active?: boolean
          provider_name?: string
          provider_slug?: string
          tutorial_content?: NonNullable<Json>
          updated_at?: string
        }
        Relationships: []
      }
      domain_verification_logs: {
        Row: {
          created_at: string
          details: Json | null
          domain_id: string
          error_message: string | null
          expected_value: string | null
          found_value: string | null
          id: string
          source: string | null
          status: string
          verification_type: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          details?: Json | null
          domain_id: string
          error_message?: string | null
          expected_value?: string | null
          found_value?: string | null
          id?: string
          source?: string | null
          status: string
          verification_type: string
        }
        Update: {
          created_at?: string
          details?: Json | null
          domain_id?: string
          error_message?: string | null
          expected_value?: string | null
          found_value?: string | null
          id?: string
          source?: string | null
          status?: string
          verification_type?: string
        }
        Relationships: [
          {
            foreignKeyName: "domain_verification_logs_domain_id_fkey"
            columns: ["domain_id"]
            isOneToOne: false
            referencedRelation: "merchant_domains"
            referencedColumns: ["id"]
          },
        ]
      }
      dunning_settings: {
        Row: {
          auto_block_enabled: boolean
          banner_enabled: boolean
          email_notifications_enabled: boolean
          grace_period_days: number
          id: string
          max_retry_attempts: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          auto_block_enabled?: boolean
          banner_enabled?: boolean
          email_notifications_enabled?: boolean
          grace_period_days?: number
          id?: string
          max_retry_attempts?: number
          updated_at?: string
        }
        Update: {
          auto_block_enabled?: boolean
          banner_enabled?: boolean
          email_notifications_enabled?: boolean
          grace_period_days?: number
          id?: string
          max_retry_attempts?: number
          updated_at?: string
        }
        Relationships: []
      }
      email_campaign_recipients: {
        Row: {
          campaign_id: string
          created_at: string
          email: string
          email_queue_id: string | null
          id: string
          last_error: string | null
          queued_at: string | null
          sent_at: string | null
          status: string
          store_id: string
          suppressed_at: string | null
        }
        ComputedFields: never
        Insert: {
          campaign_id: string
          created_at?: string
          email: string
          email_queue_id?: string | null
          id?: string
          last_error?: string | null
          queued_at?: string | null
          sent_at?: string | null
          status?: string
          store_id: string
          suppressed_at?: string | null
        }
        Update: {
          campaign_id?: string
          created_at?: string
          email?: string
          email_queue_id?: string | null
          id?: string
          last_error?: string | null
          queued_at?: string | null
          sent_at?: string | null
          status?: string
          store_id?: string
          suppressed_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "email_campaign_recipients_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "email_campaigns"
            referencedColumns: ["id"]
          },
        ]
      }
      email_campaigns: {
        Row: {
          archived_at: string | null
          archived_by: string | null
          audience_filters: NonNullable<Json>
          cancelled_at: string | null
          completed_at: string | null
          confirmed_at: string | null
          content: string
          created_at: string
          created_by: string | null
          cta_label: string | null
          cta_url: string | null
          id: string
          image_alt: string | null
          image_link_url: string | null
          image_url: string | null
          is_archived: boolean
          media_id: string | null
          name: string
          started_at: string | null
          status: string
          subject: string
          total_failed: number
          total_queued: number
          total_recipients: number
          total_sent: number
          total_suppressed: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          archived_by?: string | null
          audience_filters?: NonNullable<Json>
          cancelled_at?: string | null
          completed_at?: string | null
          confirmed_at?: string | null
          content: string
          created_at?: string
          created_by?: string | null
          cta_label?: string | null
          cta_url?: string | null
          id?: string
          image_alt?: string | null
          image_link_url?: string | null
          image_url?: string | null
          is_archived?: boolean
          media_id?: string | null
          name: string
          started_at?: string | null
          status?: string
          subject: string
          total_failed?: number
          total_queued?: number
          total_recipients?: number
          total_sent?: number
          total_suppressed?: number
          updated_at?: string
        }
        Update: {
          archived_at?: string | null
          archived_by?: string | null
          audience_filters?: NonNullable<Json>
          cancelled_at?: string | null
          completed_at?: string | null
          confirmed_at?: string | null
          content?: string
          created_at?: string
          created_by?: string | null
          cta_label?: string | null
          cta_url?: string | null
          id?: string
          image_alt?: string | null
          image_link_url?: string | null
          image_url?: string | null
          is_archived?: boolean
          media_id?: string | null
          name?: string
          started_at?: string | null
          status?: string
          subject?: string
          total_failed?: number
          total_queued?: number
          total_recipients?: number
          total_sent?: number
          total_suppressed?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "email_campaigns_media_id_fkey"
            columns: ["media_id"]
            isOneToOne: false
            referencedRelation: "media_files"
            referencedColumns: ["id"]
          },
        ]
      }
      email_logs: {
        Row: {
          attempt: number | null
          bcc_email: string | null
          category: string | null
          data_envio: string
          destinatario: string
          email_remetente: string | null
          erro: string | null
          id: string
          provider_message_id: string | null
          provider_source: string | null
          queue_id: string | null
          sent_at: string | null
          smtp_provider: string | null
          status: string
          subject: string | null
          template: string | null
          tenant_id: string | null
        }
        ComputedFields: never
        Insert: {
          attempt?: number | null
          bcc_email?: string | null
          category?: string | null
          data_envio?: string
          destinatario: string
          email_remetente?: string | null
          erro?: string | null
          id?: string
          provider_message_id?: string | null
          provider_source?: string | null
          queue_id?: string | null
          sent_at?: string | null
          smtp_provider?: string | null
          status?: string
          subject?: string | null
          template?: string | null
          tenant_id?: string | null
        }
        Update: {
          attempt?: number | null
          bcc_email?: string | null
          category?: string | null
          data_envio?: string
          destinatario?: string
          email_remetente?: string | null
          erro?: string | null
          id?: string
          provider_message_id?: string | null
          provider_source?: string | null
          queue_id?: string | null
          sent_at?: string | null
          smtp_provider?: string | null
          status?: string
          subject?: string | null
          template?: string | null
          tenant_id?: string | null
        }
        Relationships: []
      }
      email_queue: {
        Row: {
          attempts: number
          category: string
          created_at: string
          html: string | null
          id: string
          idempotency_key: string | null
          last_error: string | null
          locked_at: string | null
          locked_by: string | null
          payload: Json | null
          priority: number
          provider_message_id: string | null
          scheduled_at: string | null
          send_started_at: string | null
          sent_at: string | null
          status: string
          store_name: string | null
          subject: string
          template: string | null
          template_id: string | null
          template_name: string | null
          tenant_id: string | null
          to_email: string
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          category?: string
          created_at?: string
          html?: string | null
          id?: string
          idempotency_key?: string | null
          last_error?: string | null
          locked_at?: string | null
          locked_by?: string | null
          payload?: Json | null
          priority?: number
          provider_message_id?: string | null
          scheduled_at?: string | null
          send_started_at?: string | null
          sent_at?: string | null
          status?: string
          store_name?: string | null
          subject: string
          template?: string | null
          template_id?: string | null
          template_name?: string | null
          tenant_id?: string | null
          to_email: string
        }
        Update: {
          attempts?: number
          category?: string
          created_at?: string
          html?: string | null
          id?: string
          idempotency_key?: string | null
          last_error?: string | null
          locked_at?: string | null
          locked_by?: string | null
          payload?: Json | null
          priority?: number
          provider_message_id?: string | null
          scheduled_at?: string | null
          send_started_at?: string | null
          sent_at?: string | null
          status?: string
          store_name?: string | null
          subject?: string
          template?: string | null
          template_id?: string | null
          template_name?: string | null
          tenant_id?: string | null
          to_email?: string
        }
        Relationships: []
      }
      email_send_logs: {
        Row: {
          created_at: string
          error_message: string | null
          id: string
          recipient_email: string
          status: string
          subject: string | null
          template_id: string | null
          template_name: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          error_message?: string | null
          id?: string
          recipient_email: string
          status?: string
          subject?: string | null
          template_id?: string | null
          template_name?: string | null
        }
        Update: {
          created_at?: string
          error_message?: string | null
          id?: string
          recipient_email?: string
          status?: string
          subject?: string | null
          template_id?: string | null
          template_name?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "email_send_logs_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "email_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      email_suppressions: {
        Row: {
          created_at: string
          created_by: string | null
          email: string
          id: string
          reason: string
          source: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          email: string
          id?: string
          reason?: string
          source?: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          email?: string
          id?: string
          reason?: string
          source?: string
        }
        Relationships: []
      }
      email_templates: {
        Row: {
          created_at: string
          event_trigger: string
          html_content: string | null
          id: string
          is_active: boolean
          name: string
          pre_header: string | null
          subject: string
          text_content: string | null
          updated_at: string
          variables: Json | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_trigger: string
          html_content?: string | null
          id?: string
          is_active?: boolean
          name: string
          pre_header?: string | null
          subject?: string
          text_content?: string | null
          updated_at?: string
          variables?: Json | null
        }
        Update: {
          created_at?: string
          event_trigger?: string
          html_content?: string | null
          id?: string
          is_active?: boolean
          name?: string
          pre_header?: string | null
          subject?: string
          text_content?: string | null
          updated_at?: string
          variables?: Json | null
        }
        Relationships: []
      }
      email_unsubscribe_tokens: {
        Row: {
          created_at: string
          email: string
          expires_at: string
          id: string
          token_hash: string
          used_at: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          email: string
          expires_at?: string
          id?: string
          token_hash: string
          used_at?: string | null
        }
        Update: {
          created_at?: string
          email?: string
          expires_at?: string
          id?: string
          token_hash?: string
          used_at?: string | null
        }
        Relationships: []
      }
      faq_items: {
        Row: {
          answer: string
          created_at: string
          display_order: number
          id: string
          is_active: boolean
          question: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          answer: string
          created_at?: string
          display_order?: number
          id?: string
          is_active?: boolean
          question: string
          updated_at?: string
        }
        Update: {
          answer?: string
          created_at?: string
          display_order?: number
          id?: string
          is_active?: boolean
          question?: string
          updated_at?: string
        }
        Relationships: []
      }
      help_articles: {
        Row: {
          category_id: string
          content: string
          created_at: string
          display_order: number
          id: string
          is_active: boolean
          slug: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          category_id: string
          content: string
          created_at?: string
          display_order?: number
          id?: string
          is_active?: boolean
          slug: string
          title: string
          updated_at?: string
        }
        Update: {
          category_id?: string
          content?: string
          created_at?: string
          display_order?: number
          id?: string
          is_active?: boolean
          slug?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "help_articles_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "help_categories"
            referencedColumns: ["id"]
          },
        ]
      }
      help_categories: {
        Row: {
          created_at: string
          display_order: number
          icon: string | null
          id: string
          is_active: boolean
          name: string
          slug: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_order?: number
          icon?: string | null
          id?: string
          is_active?: boolean
          name: string
          slug: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_order?: number
          icon?: string | null
          id?: string
          is_active?: boolean
          name?: string
          slug?: string
          updated_at?: string
        }
        Relationships: []
      }
      integrations: {
        Row: {
          config: Json | null
          created_at: string
          id: string
          is_active: boolean
          last_sync: string | null
          name: string
          status: string
          type: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          config?: Json | null
          created_at?: string
          id?: string
          is_active?: boolean
          last_sync?: string | null
          name: string
          status?: string
          type: string
          updated_at?: string
        }
        Update: {
          config?: Json | null
          created_at?: string
          id?: string
          is_active?: boolean
          last_sync?: string | null
          name?: string
          status?: string
          type?: string
          updated_at?: string
        }
        Relationships: []
      }
      internal_job_tokens: {
        Row: {
          created_at: string
          job_name: string
          token: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          job_name: string
          token: string
        }
        Update: {
          created_at?: string
          job_name?: string
          token?: string
        }
        Relationships: []
      }
      invoices: {
        Row: {
          amount: number
          brand_account_id: string | null
          contract_acceptance_id: string | null
          created_at: string
          due_date: string
          id: string
          invoice_id: string | null
          mp_payment_id: string | null
          notes: string | null
          paid_at: string | null
          payment_link: string | null
          payment_method: string | null
          plan: string | null
          reference_period_end: string
          reference_period_start: string
          status: string
          subscriber_id: string
          subscription_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          brand_account_id?: string | null
          contract_acceptance_id?: string | null
          created_at?: string
          due_date: string
          id?: string
          invoice_id?: string | null
          mp_payment_id?: string | null
          notes?: string | null
          paid_at?: string | null
          payment_link?: string | null
          payment_method?: string | null
          plan?: string | null
          reference_period_end: string
          reference_period_start: string
          status?: string
          subscriber_id: string
          subscription_id?: string | null
          updated_at?: string
        }
        Update: {
          amount?: number
          brand_account_id?: string | null
          contract_acceptance_id?: string | null
          created_at?: string
          due_date?: string
          id?: string
          invoice_id?: string | null
          mp_payment_id?: string | null
          notes?: string | null
          paid_at?: string | null
          payment_link?: string | null
          payment_method?: string | null
          plan?: string | null
          reference_period_end?: string
          reference_period_start?: string
          status?: string
          subscriber_id?: string
          subscription_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "invoices_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invoices_contract_acceptance_id_fkey"
            columns: ["contract_acceptance_id"]
            isOneToOne: false
            referencedRelation: "plan_contract_acceptances"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invoices_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invoices_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invoices_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "invoices_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      landing_response_templates: {
        Row: {
          assunto: string
          categoria: string
          created_at: string
          id: string
          mensagem: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assunto: string
          categoria: string
          created_at?: string
          id?: string
          mensagem: string
          updated_at?: string
        }
        Update: {
          assunto?: string
          categoria?: string
          created_at?: string
          id?: string
          mensagem?: string
          updated_at?: string
        }
        Relationships: []
      }
      legal_archive_accounts: {
        Row: {
          billing_history: Json | null
          cpf_cnpj_hash: string | null
          created_at: string
          deleted_at: string
          deletion_audit: NonNullable<Json>
          deletion_details: string | null
          deletion_reason: string | null
          export_available: boolean
          export_file_path: string | null
          id: string
          last_export_at: string | null
          merchant_id: string
          plan_history: Json | null
          primary_email: string | null
          privacy_acceptance_logs: Json | null
          retention_policy_version: string
          retention_until: string
          store_name: string | null
          terms_acceptance_logs: Json | null
          ticket_id: string | null
        }
        ComputedFields: never
        Insert: {
          billing_history?: Json | null
          cpf_cnpj_hash?: string | null
          created_at: string
          deleted_at?: string
          deletion_audit?: NonNullable<Json>
          deletion_details?: string | null
          deletion_reason?: string | null
          export_available?: boolean
          export_file_path?: string | null
          id?: string
          last_export_at?: string | null
          merchant_id: string
          plan_history?: Json | null
          primary_email?: string | null
          privacy_acceptance_logs?: Json | null
          retention_policy_version?: string
          retention_until: string
          store_name?: string | null
          terms_acceptance_logs?: Json | null
          ticket_id?: string | null
        }
        Update: {
          billing_history?: Json | null
          cpf_cnpj_hash?: string | null
          created_at?: string
          deleted_at?: string
          deletion_audit?: NonNullable<Json>
          deletion_details?: string | null
          deletion_reason?: string | null
          export_available?: boolean
          export_file_path?: string | null
          id?: string
          last_export_at?: string | null
          merchant_id?: string
          plan_history?: Json | null
          primary_email?: string | null
          privacy_acceptance_logs?: Json | null
          retention_policy_version?: string
          retention_until?: string
          store_name?: string | null
          terms_acceptance_logs?: Json | null
          ticket_id?: string | null
        }
        Relationships: []
      }
      marca_recurrence_cancellations: {
        Row: {
          actor_id: string | null
          claim_token: string | null
          claimed_at: string | null
          created_at: string
          provider_reference: string
          result: Json | null
          state: string
          store_id: string
          subscription_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actor_id?: string | null
          claim_token?: string | null
          claimed_at?: string | null
          created_at?: string
          provider_reference: string
          result?: Json | null
          state?: string
          store_id: string
          subscription_id: string
          updated_at?: string
        }
        Update: {
          actor_id?: string | null
          claim_token?: string | null
          claimed_at?: string | null
          created_at?: string
          provider_reference?: string
          result?: Json | null
          state?: string
          store_id?: string
          subscription_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marca_recurrence_cancellations_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: true
            referencedRelation: "master_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marca_recurrence_cancellations_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      marca_scheduled_upgrades: {
        Row: {
          activated_at: string | null
          brand_account_id: string
          cancelled_at: string | null
          contract_acceptance_id: string
          created_at: string
          currency: string
          effective_at: string
          expired_at: string | null
          frozen_amount: number
          grace_until: string
          id: string
          source_billing_cycle: string
          source_payment_method: string
          source_plan_id: string
          source_subscription_id: string
          status: string
          status_reason: string | null
          store_profile_id: string
          target_billing_cycle: string
          target_subscription_id: string | null
          transition_mode: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          activated_at?: string | null
          brand_account_id: string
          cancelled_at?: string | null
          contract_acceptance_id: string
          created_at?: string
          currency?: string
          effective_at: string
          expired_at?: string | null
          frozen_amount: number
          grace_until: string
          id?: string
          source_billing_cycle: string
          source_payment_method: string
          source_plan_id: string
          source_subscription_id: string
          status?: string
          status_reason?: string | null
          store_profile_id: string
          target_billing_cycle: string
          target_subscription_id?: string | null
          transition_mode?: string
          updated_at?: string
        }
        Update: {
          activated_at?: string | null
          brand_account_id?: string
          cancelled_at?: string | null
          contract_acceptance_id?: string
          created_at?: string
          currency?: string
          effective_at?: string
          expired_at?: string | null
          frozen_amount?: number
          grace_until?: string
          id?: string
          source_billing_cycle?: string
          source_payment_method?: string
          source_plan_id?: string
          source_subscription_id?: string
          status?: string
          status_reason?: string | null
          store_profile_id?: string
          target_billing_cycle?: string
          target_subscription_id?: string | null
          transition_mode?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marca_scheduled_upgrades_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marca_scheduled_upgrades_contract_acceptance_id_fkey"
            columns: ["contract_acceptance_id"]
            isOneToOne: false
            referencedRelation: "plan_contract_acceptances"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marca_scheduled_upgrades_source_subscription_id_fkey"
            columns: ["source_subscription_id"]
            isOneToOne: false
            referencedRelation: "master_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marca_scheduled_upgrades_source_subscription_id_fkey"
            columns: ["source_subscription_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marca_scheduled_upgrades_target_subscription_id_fkey"
            columns: ["target_subscription_id"]
            isOneToOne: false
            referencedRelation: "master_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "marca_scheduled_upgrades_target_subscription_id_fkey"
            columns: ["target_subscription_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      marca_store_creation_requests: {
        Row: {
          actor_id: string
          attempt_token: string
          brand_account_id: string
          created_at: string
          email_normalized: string
          failure_code: string | null
          id: string
          idempotency_key: string
          lease_expires_at: string
          owner_name: string
          status: string
          store_id: string | null
          store_name: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          actor_id: string
          attempt_token?: string
          brand_account_id: string
          created_at?: string
          email_normalized: string
          failure_code?: string | null
          id?: string
          idempotency_key: string
          lease_expires_at?: string
          owner_name: string
          status?: string
          store_id?: string | null
          store_name: string
          updated_at?: string
        }
        Update: {
          actor_id?: string
          attempt_token?: string
          brand_account_id?: string
          created_at?: string
          email_normalized?: string
          failure_code?: string | null
          id?: string
          idempotency_key?: string
          lease_expires_at?: string
          owner_name?: string
          status?: string
          store_id?: string | null
          store_name?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "marca_store_creation_requests_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
        ]
      }
      marketing_settings: {
        Row: {
          created_at: string
          domain_verification_code: string | null
          domain_verified: boolean
          google_ads_enabled: boolean
          google_ads_id: string | null
          gtm_enabled: boolean
          gtm_id: string | null
          id: string
          instagram_shopping_connected_at: string | null
          instagram_shopping_status: string
          meta_pixel_enabled: boolean
          meta_pixel_id: string | null
          tiktok_pixel_enabled: boolean
          tiktok_pixel_id: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          domain_verification_code?: string | null
          domain_verified?: boolean
          google_ads_enabled?: boolean
          google_ads_id?: string | null
          gtm_enabled?: boolean
          gtm_id?: string | null
          id?: string
          instagram_shopping_connected_at?: string | null
          instagram_shopping_status?: string
          meta_pixel_enabled?: boolean
          meta_pixel_id?: string | null
          tiktok_pixel_enabled?: boolean
          tiktok_pixel_id?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          domain_verification_code?: string | null
          domain_verified?: boolean
          google_ads_enabled?: boolean
          google_ads_id?: string | null
          gtm_enabled?: boolean
          gtm_id?: string | null
          id?: string
          instagram_shopping_connected_at?: string | null
          instagram_shopping_status?: string
          meta_pixel_enabled?: boolean
          meta_pixel_id?: string | null
          tiktok_pixel_enabled?: boolean
          tiktok_pixel_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      master_payment_gateways: {
        Row: {
          created_at: string
          display_name: string
          environment: string
          gateway_name: string
          id: string
          is_active: boolean
          is_default: boolean
          mercadopago_access_token: string | null
          mercadopago_public_key: string | null
          mercadopago_webhook_secret: string | null
          pagbank_email: string | null
          pagbank_token: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          display_name: string
          environment?: string
          gateway_name: string
          id?: string
          is_active?: boolean
          is_default?: boolean
          mercadopago_access_token?: string | null
          mercadopago_public_key?: string | null
          mercadopago_webhook_secret?: string | null
          pagbank_email?: string | null
          pagbank_token?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          display_name?: string
          environment?: string
          gateway_name?: string
          id?: string
          is_active?: boolean
          is_default?: boolean
          mercadopago_access_token?: string | null
          mercadopago_public_key?: string | null
          mercadopago_webhook_secret?: string | null
          pagbank_email?: string | null
          pagbank_token?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      master_plans: {
        Row: {
          annual_discount_percent: number | null
          created_at: string | null
          display_name: string
          features: Json | null
          id: string
          is_active: boolean | null
          monthly_price: number
          plan_id: string
          updated_at: string | null
        }
        ComputedFields: never
        Insert: {
          annual_discount_percent?: number | null
          created_at?: string | null
          display_name: string
          features?: Json | null
          id?: string
          is_active?: boolean | null
          monthly_price: number
          plan_id: string
          updated_at?: string | null
        }
        Update: {
          annual_discount_percent?: number | null
          created_at?: string | null
          display_name?: string
          features?: Json | null
          id?: string
          is_active?: boolean | null
          monthly_price?: number
          plan_id?: string
          updated_at?: string | null
        }
        Relationships: []
      }
      master_subscription_logs: {
        Row: {
          created_at: string
          event_description: string | null
          event_type: string
          id: string
          ip_address: string | null
          metadata: Json | null
          payment_id: string | null
          subscription_id: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_description?: string | null
          event_type: string
          id?: string
          ip_address?: string | null
          metadata?: Json | null
          payment_id?: string | null
          subscription_id?: string | null
          user_id?: string | null
        }
        Update: {
          created_at?: string
          event_description?: string | null
          event_type?: string
          id?: string
          ip_address?: string | null
          metadata?: Json | null
          payment_id?: string | null
          subscription_id?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "master_subscription_logs_payment_id_fkey"
            columns: ["payment_id"]
            isOneToOne: false
            referencedRelation: "master_subscription_payments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_logs_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "master_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_logs_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      master_subscription_payments: {
        Row: {
          amount: number
          attempt_number: number | null
          boleto_barcode: string | null
          boleto_digitable_line: string | null
          boleto_expires_at: string | null
          boleto_url: string | null
          created_at: string
          decline_code: string | null
          decline_type: string | null
          gateway: string
          gateway_payment_id: string | null
          gateway_response: Json | null
          gateway_status: string | null
          id: string
          idempotency_key: string | null
          paid_at: string | null
          payment_method: string
          pix_expires_at: string | null
          pix_qr_code: string | null
          pix_qr_code_base64: string | null
          refunded_at: string | null
          status: string
          subscription_id: string
          updated_at: string
          user_id: string
          user_message: string | null
        }
        ComputedFields: never
        Insert: {
          amount: number
          attempt_number?: number | null
          boleto_barcode?: string | null
          boleto_digitable_line?: string | null
          boleto_expires_at?: string | null
          boleto_url?: string | null
          created_at?: string
          decline_code?: string | null
          decline_type?: string | null
          gateway: string
          gateway_payment_id?: string | null
          gateway_response?: Json | null
          gateway_status?: string | null
          id?: string
          idempotency_key?: string | null
          paid_at?: string | null
          payment_method: string
          pix_expires_at?: string | null
          pix_qr_code?: string | null
          pix_qr_code_base64?: string | null
          refunded_at?: string | null
          status?: string
          subscription_id: string
          updated_at?: string
          user_id: string
          user_message?: string | null
        }
        Update: {
          amount?: number
          attempt_number?: number | null
          boleto_barcode?: string | null
          boleto_digitable_line?: string | null
          boleto_expires_at?: string | null
          boleto_url?: string | null
          created_at?: string
          decline_code?: string | null
          decline_type?: string | null
          gateway?: string
          gateway_payment_id?: string | null
          gateway_response?: Json | null
          gateway_status?: string | null
          id?: string
          idempotency_key?: string | null
          paid_at?: string | null
          payment_method?: string
          pix_expires_at?: string | null
          pix_qr_code?: string | null
          pix_qr_code_base64?: string | null
          refunded_at?: string | null
          status?: string
          subscription_id?: string
          updated_at?: string
          user_id?: string
          user_message?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "master_subscription_payments_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "master_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_payments_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      master_subscription_regularizations: {
        Row: {
          amount: number
          applied_at: string | null
          billing_cycle: string
          charge_attempts: number
          charging_until: string | null
          closed_at: string | null
          created_at: string
          gateway_payment_id: string | null
          id: string
          idempotency_key: string
          invoice_id: string
          monthly_price: number
          payment_id: string | null
          pix_expires_at: string
          plan_id: string
          status: string
          subscription_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          applied_at?: string | null
          billing_cycle: string
          charge_attempts?: number
          charging_until?: string | null
          closed_at?: string | null
          created_at?: string
          gateway_payment_id?: string | null
          id?: string
          idempotency_key: string
          invoice_id: string
          monthly_price: number
          payment_id?: string | null
          pix_expires_at: string
          plan_id: string
          status?: string
          subscription_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          amount?: number
          applied_at?: string | null
          billing_cycle?: string
          charge_attempts?: number
          charging_until?: string | null
          closed_at?: string | null
          created_at?: string
          gateway_payment_id?: string | null
          id?: string
          idempotency_key?: string
          invoice_id?: string
          monthly_price?: number
          payment_id?: string | null
          pix_expires_at?: string
          plan_id?: string
          status?: string
          subscription_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "master_subscription_regularizations_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: true
            referencedRelation: "invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_regularizations_payment_id_fkey"
            columns: ["payment_id"]
            isOneToOne: true
            referencedRelation: "master_subscription_payments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_regularizations_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "master_subscriptions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_regularizations_subscription_id_fkey"
            columns: ["subscription_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_subscriptions"
            referencedColumns: ["id"]
          },
        ]
      }
      master_subscription_webhook_applications: {
        Row: {
          applied_at: string
          gateway_payment_id: string
          intended_plan: string
          invoice_id: string
          payment_id: string
          period_end: string
        }
        ComputedFields: never
        Insert: {
          applied_at?: string
          gateway_payment_id: string
          intended_plan: string
          invoice_id: string
          payment_id: string
          period_end: string
        }
        Update: {
          applied_at?: string
          gateway_payment_id?: string
          intended_plan?: string
          invoice_id?: string
          payment_id?: string
          period_end?: string
        }
        Relationships: [
          {
            foreignKeyName: "master_subscription_webhook_applications_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "invoices"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscription_webhook_applications_payment_id_fkey"
            columns: ["payment_id"]
            isOneToOne: true
            referencedRelation: "master_subscription_payments"
            referencedColumns: ["id"]
          },
        ]
      }
      master_subscription_webhook_receipts: {
        Row: {
          claim_token: string
          completed_at: string | null
          created_at: string
          event_key: string
          lease_until: string
          resource_id: string
          state: string
          topic: string
        }
        ComputedFields: never
        Insert: {
          claim_token?: string
          completed_at?: string | null
          created_at?: string
          event_key: string
          lease_until?: string
          resource_id: string
          state?: string
          topic: string
        }
        Update: {
          claim_token?: string
          completed_at?: string | null
          created_at?: string
          event_key?: string
          lease_until?: string
          resource_id?: string
          state?: string
          topic?: string
        }
        Relationships: []
      }
      master_subscriptions: {
        Row: {
          billing_cycle: string
          brand_account_id: string | null
          cancelled_at: string | null
          card_brand: string | null
          card_last_four: string | null
          card_token: string | null
          contract_acceptance_id: string | null
          created_at: string
          current_period_end: string | null
          current_period_start: string | null
          decline_type: string | null
          discount_percent: number | null
          downgrade_reason: string | null
          downgraded_at: string | null
          gateway: string
          gateway_customer_id: string | null
          gateway_subscription_id: string | null
          grace_period_ends_at: string | null
          id: string
          last_decline_code: string | null
          last_decline_message: string | null
          last_retry_at: string | null
          monthly_price: number
          next_retry_at: string | null
          no_charge: boolean | null
          origin: string | null
          payment_method: string | null
          pending_plan_id: string | null
          plan_id: string
          previous_plan_id: string | null
          recurring_consent_accepted: boolean | null
          recurring_consent_accepted_at: string | null
          recurring_consent_ip: string | null
          requires_card_update: boolean | null
          retry_count: number | null
          source_plan_id: string | null
          source_profile_id: string | null
          started_at: string | null
          status: string
          total_amount: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          billing_cycle: string
          brand_account_id?: string | null
          cancelled_at?: string | null
          card_brand?: string | null
          card_last_four?: string | null
          card_token?: string | null
          contract_acceptance_id?: string | null
          created_at?: string
          current_period_end?: string | null
          current_period_start?: string | null
          decline_type?: string | null
          discount_percent?: number | null
          downgrade_reason?: string | null
          downgraded_at?: string | null
          gateway: string
          gateway_customer_id?: string | null
          gateway_subscription_id?: string | null
          grace_period_ends_at?: string | null
          id?: string
          last_decline_code?: string | null
          last_decline_message?: string | null
          last_retry_at?: string | null
          monthly_price: number
          next_retry_at?: string | null
          no_charge?: boolean | null
          origin?: string | null
          payment_method?: string | null
          pending_plan_id?: string | null
          plan_id: string
          previous_plan_id?: string | null
          recurring_consent_accepted?: boolean | null
          recurring_consent_accepted_at?: string | null
          recurring_consent_ip?: string | null
          requires_card_update?: boolean | null
          retry_count?: number | null
          source_plan_id?: string | null
          source_profile_id?: string | null
          started_at?: string | null
          status?: string
          total_amount: number
          updated_at?: string
          user_id: string
        }
        Update: {
          billing_cycle?: string
          brand_account_id?: string | null
          cancelled_at?: string | null
          card_brand?: string | null
          card_last_four?: string | null
          card_token?: string | null
          contract_acceptance_id?: string | null
          created_at?: string
          current_period_end?: string | null
          current_period_start?: string | null
          decline_type?: string | null
          discount_percent?: number | null
          downgrade_reason?: string | null
          downgraded_at?: string | null
          gateway?: string
          gateway_customer_id?: string | null
          gateway_subscription_id?: string | null
          grace_period_ends_at?: string | null
          id?: string
          last_decline_code?: string | null
          last_decline_message?: string | null
          last_retry_at?: string | null
          monthly_price?: number
          next_retry_at?: string | null
          no_charge?: boolean | null
          origin?: string | null
          payment_method?: string | null
          pending_plan_id?: string | null
          plan_id?: string
          previous_plan_id?: string | null
          recurring_consent_accepted?: boolean | null
          recurring_consent_accepted_at?: string | null
          recurring_consent_ip?: string | null
          requires_card_update?: boolean | null
          retry_count?: number | null
          source_plan_id?: string | null
          source_profile_id?: string | null
          started_at?: string | null
          status?: string
          total_amount?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "master_subscriptions_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "master_subscriptions_contract_acceptance_id_fkey"
            columns: ["contract_acceptance_id"]
            isOneToOne: false
            referencedRelation: "plan_contract_acceptances"
            referencedColumns: ["id"]
          },
        ]
      }
      media_files: {
        Row: {
          created_at: string
          file_path: string
          file_type: string
          height: number | null
          id: string
          mime_type: string | null
          name: string
          size: number
          updated_at: string
          uploaded_by: string | null
          url: string
          usage_count: number
          width: number | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          file_path: string
          file_type: string
          height?: number | null
          id?: string
          mime_type?: string | null
          name: string
          size: number
          updated_at?: string
          uploaded_by?: string | null
          url: string
          usage_count?: number
          width?: number | null
        }
        Update: {
          created_at?: string
          file_path?: string
          file_type?: string
          height?: number | null
          id?: string
          mime_type?: string | null
          name?: string
          size?: number
          updated_at?: string
          uploaded_by?: string | null
          url?: string
          usage_count?: number
          width?: number | null
        }
        Relationships: []
      }
      melhor_envio_settings: {
        Row: {
          api_key: string
          created_at: string
          environment: string
          id: string
          is_active: boolean
          updated_at: string
          user_id: string
          user_id_melhor_envio: string | null
        }
        ComputedFields: never
        Insert: {
          api_key: string
          created_at?: string
          environment?: string
          id?: string
          is_active?: boolean
          updated_at?: string
          user_id: string
          user_id_melhor_envio?: string | null
        }
        Update: {
          api_key?: string
          created_at?: string
          environment?: string
          id?: string
          is_active?: boolean
          updated_at?: string
          user_id?: string
          user_id_melhor_envio?: string | null
        }
        Relationships: []
      }
      merchant_domains: {
        Row: {
          activated_at: string | null
          consecutive_dns_failures: number
          created_at: string
          detected_nameservers: string[]
          disconnected_at: string | null
          dns_a_verified: boolean
          dns_cname_verified: boolean
          dns_error_message: string | null
          dns_provider: string | null
          dns_verified_at: string | null
          domain: string
          domain_type: string
          expected_cname: string | null
          expected_ip: string | null
          external_created_at: string | null
          external_error: string | null
          external_hostname_id: string | null
          external_last_check_at: string | null
          external_observation: Json | null
          flow_version: number
          id: string
          infrastructure_provider: string | null
          is_active: boolean
          last_dns_check: string | null
          last_ssl_check: string | null
          last_verification_result: Json | null
          merchant_id: string
          needs_reverification: boolean
          normalized_domain: string | null
          ownership_verified_at: string | null
          provision_attempts: number
          provision_next_retry_at: string | null
          redirect_old_link: boolean
          released_at: string | null
          routing_status: string
          ssl_error_message: string | null
          ssl_status: string | null
          status: string
          updated_at: string
          v2_state: string | null
          verification_expires_at: string | null
          verification_token: string | null
        }
        ComputedFields: never
        Insert: {
          activated_at?: string | null
          consecutive_dns_failures?: number
          created_at?: string
          detected_nameservers?: string[]
          disconnected_at?: string | null
          dns_a_verified?: boolean
          dns_cname_verified?: boolean
          dns_error_message?: string | null
          dns_provider?: string | null
          dns_verified_at?: string | null
          domain: string
          domain_type?: string
          expected_cname?: string | null
          expected_ip?: string | null
          external_created_at?: string | null
          external_error?: string | null
          external_hostname_id?: string | null
          external_last_check_at?: string | null
          external_observation?: Json | null
          flow_version?: number
          id?: string
          infrastructure_provider?: string | null
          is_active?: boolean
          last_dns_check?: string | null
          last_ssl_check?: string | null
          last_verification_result?: Json | null
          merchant_id: string
          needs_reverification?: boolean
          normalized_domain?: string | null
          ownership_verified_at?: string | null
          provision_attempts?: number
          provision_next_retry_at?: string | null
          redirect_old_link?: boolean
          released_at?: string | null
          routing_status?: string
          ssl_error_message?: string | null
          ssl_status?: string | null
          status?: string
          updated_at?: string
          v2_state?: string | null
          verification_expires_at?: string | null
          verification_token?: string | null
        }
        Update: {
          activated_at?: string | null
          consecutive_dns_failures?: number
          created_at?: string
          detected_nameservers?: string[]
          disconnected_at?: string | null
          dns_a_verified?: boolean
          dns_cname_verified?: boolean
          dns_error_message?: string | null
          dns_provider?: string | null
          dns_verified_at?: string | null
          domain?: string
          domain_type?: string
          expected_cname?: string | null
          expected_ip?: string | null
          external_created_at?: string | null
          external_error?: string | null
          external_hostname_id?: string | null
          external_last_check_at?: string | null
          external_observation?: Json | null
          flow_version?: number
          id?: string
          infrastructure_provider?: string | null
          is_active?: boolean
          last_dns_check?: string | null
          last_ssl_check?: string | null
          last_verification_result?: Json | null
          merchant_id?: string
          needs_reverification?: boolean
          normalized_domain?: string | null
          ownership_verified_at?: string | null
          provision_attempts?: number
          provision_next_retry_at?: string | null
          redirect_old_link?: boolean
          released_at?: string | null
          routing_status?: string
          ssl_error_message?: string | null
          ssl_status?: string | null
          status?: string
          updated_at?: string
          v2_state?: string | null
          verification_expires_at?: string | null
          verification_token?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "merchant_domains_merchant_id_fkey"
            columns: ["merchant_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merchant_domains_merchant_id_fkey"
            columns: ["merchant_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merchant_domains_merchant_id_fkey"
            columns: ["merchant_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merchant_domains_merchant_id_fkey"
            columns: ["merchant_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      merchant_store_memberships: {
        Row: {
          active: boolean
          authorization_approved: boolean
          created_at: string
          created_by: string | null
          id: string
          permission: string
          store_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          authorization_approved?: boolean
          created_at?: string
          created_by?: string | null
          id?: string
          permission?: string
          store_id: string
          user_id: string
        }
        Update: {
          active?: boolean
          authorization_approved?: boolean
          created_at?: string
          created_by?: string | null
          id?: string
          permission?: string
          store_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "merchant_store_memberships_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merchant_store_memberships_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merchant_store_memberships_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "merchant_store_memberships_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      merchant_support_ticket_messages: {
        Row: {
          created_at: string
          id: string
          legacy_source: string | null
          message: string
          sender_type: string
          sender_user_id: string | null
          ticket_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          legacy_source?: string | null
          message: string
          sender_type: string
          sender_user_id?: string | null
          ticket_id: string
        }
        Update: {
          created_at?: string
          id?: string
          legacy_source?: string | null
          message?: string
          sender_type?: string
          sender_user_id?: string | null
          ticket_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "merchant_support_ticket_messages_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: false
            referencedRelation: "merchant_support_tickets"
            referencedColumns: ["id"]
          },
        ]
      }
      merchant_support_tickets: {
        Row: {
          answered_at: string | null
          category: string | null
          created_at: string
          deleted_by_admin: boolean
          deleted_by_merchant: boolean
          id: string
          last_interaction_at: string | null
          last_interaction_by: string | null
          merchant_id: string
          message: string
          read_at: string | null
          response: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          answered_at?: string | null
          category?: string | null
          created_at?: string
          deleted_by_admin?: boolean
          deleted_by_merchant?: boolean
          id?: string
          last_interaction_at?: string | null
          last_interaction_by?: string | null
          merchant_id: string
          message: string
          read_at?: string | null
          response?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          answered_at?: string | null
          category?: string | null
          created_at?: string
          deleted_by_admin?: boolean
          deleted_by_merchant?: boolean
          id?: string
          last_interaction_at?: string | null
          last_interaction_by?: string | null
          merchant_id?: string
          message?: string
          read_at?: string | null
          response?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: []
      }
      onboarding_feature_flags: {
        Row: {
          description: string | null
          enabled: boolean
          flag_key: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          description?: string | null
          enabled?: boolean
          flag_key: string
          updated_at?: string
        }
        Update: {
          description?: string | null
          enabled?: boolean
          flag_key?: string
          updated_at?: string
        }
        Relationships: []
      }
      order_items: {
        Row: {
          created_at: string
          id: string
          item_position: number | null
          order_id: string
          product_id: string | null
          product_name: string
          product_price: number
          quantity: number
          subtotal: number
          variant_id: string | null
          variant_sku: string | null
          variations: Json | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          item_position?: number | null
          order_id: string
          product_id?: string | null
          product_name: string
          product_price: number
          quantity: number
          subtotal: number
          variant_id?: string | null
          variant_sku?: string | null
          variations?: Json | null
        }
        Update: {
          created_at?: string
          id?: string
          item_position?: number | null
          order_id?: string
          product_id?: string | null
          product_name?: string
          product_price?: number
          quantity?: number
          subtotal?: number
          variant_id?: string | null
          variant_sku?: string | null
          variations?: Json | null
        }
        Relationships: [
          {
            foreignKeyName: "order_items_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_items_variant_id_fkey"
            columns: ["variant_id"]
            isOneToOne: false
            referencedRelation: "product_variants"
            referencedColumns: ["id"]
          },
        ]
      }
      order_rate_limit: {
        Row: {
          created_at: string
          id: string
          ip_address: string
          order_count: number
          window_start: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          ip_address: string
          order_count?: number
          window_start?: string
        }
        Update: {
          created_at?: string
          id?: string
          ip_address?: string
          order_count?: number
          window_start?: string
        }
        Relationships: []
      }
      order_stock_movements: {
        Row: {
          created_at: string
          id: string
          kind: string
          order_id: string
          order_item_id: string
          product_id: string | null
          quantity: number
          reason: string | null
          store_id: string
          variant_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          kind: string
          order_id: string
          order_item_id: string
          product_id?: string | null
          quantity: number
          reason?: string | null
          store_id: string
          variant_id?: string | null
        }
        Update: {
          created_at?: string
          id?: string
          kind?: string
          order_id?: string
          order_item_id?: string
          product_id?: string | null
          quantity?: number
          reason?: string | null
          store_id?: string
          variant_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "order_stock_movements_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_stock_movements_order_item_id_fkey"
            columns: ["order_item_id"]
            isOneToOne: false
            referencedRelation: "order_items"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_stock_movements_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_stock_movements_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "order_stock_movements_variant_id_fkey"
            columns: ["variant_id"]
            isOneToOne: false
            referencedRelation: "product_variants"
            referencedColumns: ["id"]
          },
        ]
      }
      orders: {
        Row: {
          boleto_barcode: string | null
          boleto_digitable_line: string | null
          boleto_expires_at: string | null
          boleto_payment_id: string | null
          boleto_payment_status: string | null
          boleto_url: string | null
          card_payment_id: string | null
          checkout_origin: string | null
          created_at: string
          customer_address: string | null
          customer_email: string | null
          customer_id: string | null
          customer_name: string
          customer_phone: string | null
          delivery_fee: number | null
          delivery_method: string | null
          id: string
          is_guest_order: boolean
          last_item_position: number | null
          notes: string | null
          order_format_version: number | null
          order_number: string | null
          order_source: string
          payment_method: string | null
          payment_status: string
          pix_expires_at: string | null
          pix_payment_id: string | null
          pix_payment_status: string | null
          pix_qr_code: string | null
          pix_qr_code_base64: string | null
          status: string
          store_owner_id: string
          subtotal: number | null
          total_amount: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          boleto_barcode?: string | null
          boleto_digitable_line?: string | null
          boleto_expires_at?: string | null
          boleto_payment_id?: string | null
          boleto_payment_status?: string | null
          boleto_url?: string | null
          card_payment_id?: string | null
          checkout_origin?: string | null
          created_at?: string
          customer_address?: string | null
          customer_email?: string | null
          customer_id?: string | null
          customer_name: string
          customer_phone?: string | null
          delivery_fee?: number | null
          delivery_method?: string | null
          id?: string
          is_guest_order?: boolean
          last_item_position?: number | null
          notes?: string | null
          order_format_version?: number | null
          order_number?: string | null
          order_source?: string
          payment_method?: string | null
          payment_status?: string
          pix_expires_at?: string | null
          pix_payment_id?: string | null
          pix_payment_status?: string | null
          pix_qr_code?: string | null
          pix_qr_code_base64?: string | null
          status?: string
          store_owner_id: string
          subtotal?: number | null
          total_amount: number
          updated_at?: string
        }
        Update: {
          boleto_barcode?: string | null
          boleto_digitable_line?: string | null
          boleto_expires_at?: string | null
          boleto_payment_id?: string | null
          boleto_payment_status?: string | null
          boleto_url?: string | null
          card_payment_id?: string | null
          checkout_origin?: string | null
          created_at?: string
          customer_address?: string | null
          customer_email?: string | null
          customer_id?: string | null
          customer_name?: string
          customer_phone?: string | null
          delivery_fee?: number | null
          delivery_method?: string | null
          id?: string
          is_guest_order?: boolean
          last_item_position?: number | null
          notes?: string | null
          order_format_version?: number | null
          order_number?: string | null
          order_source?: string
          payment_method?: string | null
          payment_status?: string
          pix_expires_at?: string | null
          pix_payment_id?: string | null
          pix_payment_status?: string | null
          pix_qr_code?: string | null
          pix_qr_code_base64?: string | null
          status?: string
          store_owner_id?: string
          subtotal?: number | null
          total_amount?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "orders_boleto_payment_id_fkey"
            columns: ["boleto_payment_id"]
            isOneToOne: false
            referencedRelation: "boleto_payments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "orders_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      payment_settings: {
        Row: {
          boleto_enabled: boolean | null
          boleto_provider: string | null
          created_at: string
          credit_card_enabled: boolean | null
          credit_card_installments_no_interest: number | null
          credit_card_provider: string | null
          id: string
          infinitepay_client_id: string | null
          infinitepay_client_secret: string | null
          infinitepay_client_secret_set: boolean
          infinitepay_enabled: boolean | null
          infinitepay_handle: string | null
          infinitepay_webhook_secret: string | null
          infinitepay_webhook_secret_set: boolean
          mercadopago_accepts_credit: boolean | null
          mercadopago_accepts_pix: boolean | null
          mercadopago_access_token: string | null
          mercadopago_access_token_set: boolean
          mercadopago_enabled: boolean
          mercadopago_installments_free: number | null
          mercadopago_pix_discount: number | null
          mercadopago_public_key: string | null
          mercadopago_webhook_secret: string | null
          mercadopago_webhook_secret_set: boolean
          pagbank_accepts_credit: boolean | null
          pagbank_accepts_pix: boolean | null
          pagbank_email: string | null
          pagbank_enabled: boolean
          pagbank_token: string | null
          pagbank_token_set: boolean
          pagbank_webhook_secret: string | null
          pagbank_webhook_secret_set: boolean
          pix_discount_percent: number | null
          pix_enabled: boolean | null
          pix_provider: string | null
          stone_ton_enabled: boolean | null
          stone_ton_merchant_id: string | null
          stone_ton_public_key: string | null
          stone_ton_secret_key: string | null
          stone_ton_secret_key_set: boolean
          updated_at: string
          user_id: string
          whatsapp_accepts_cash: boolean | null
          whatsapp_accepts_credit: boolean | null
          whatsapp_accepts_debit: boolean | null
          whatsapp_accepts_pix: boolean | null
          whatsapp_accepts_transfer: boolean | null
          whatsapp_enabled: boolean
          whatsapp_number: string | null
        }
        ComputedFields: never
        Insert: {
          boleto_enabled?: boolean | null
          boleto_provider?: string | null
          created_at?: string
          credit_card_enabled?: boolean | null
          credit_card_installments_no_interest?: number | null
          credit_card_provider?: string | null
          id?: string
          infinitepay_client_id?: string | null
          infinitepay_client_secret?: string | null
          infinitepay_client_secret_set?: boolean
          infinitepay_enabled?: boolean | null
          infinitepay_handle?: string | null
          infinitepay_webhook_secret?: string | null
          infinitepay_webhook_secret_set?: boolean
          mercadopago_accepts_credit?: boolean | null
          mercadopago_accepts_pix?: boolean | null
          mercadopago_access_token?: string | null
          mercadopago_access_token_set?: boolean
          mercadopago_enabled?: boolean
          mercadopago_installments_free?: number | null
          mercadopago_pix_discount?: number | null
          mercadopago_public_key?: string | null
          mercadopago_webhook_secret?: string | null
          mercadopago_webhook_secret_set?: boolean
          pagbank_accepts_credit?: boolean | null
          pagbank_accepts_pix?: boolean | null
          pagbank_email?: string | null
          pagbank_enabled?: boolean
          pagbank_token?: string | null
          pagbank_token_set?: boolean
          pagbank_webhook_secret?: string | null
          pagbank_webhook_secret_set?: boolean
          pix_discount_percent?: number | null
          pix_enabled?: boolean | null
          pix_provider?: string | null
          stone_ton_enabled?: boolean | null
          stone_ton_merchant_id?: string | null
          stone_ton_public_key?: string | null
          stone_ton_secret_key?: string | null
          stone_ton_secret_key_set?: boolean
          updated_at?: string
          user_id: string
          whatsapp_accepts_cash?: boolean | null
          whatsapp_accepts_credit?: boolean | null
          whatsapp_accepts_debit?: boolean | null
          whatsapp_accepts_pix?: boolean | null
          whatsapp_accepts_transfer?: boolean | null
          whatsapp_enabled?: boolean
          whatsapp_number?: string | null
        }
        Update: {
          boleto_enabled?: boolean | null
          boleto_provider?: string | null
          created_at?: string
          credit_card_enabled?: boolean | null
          credit_card_installments_no_interest?: number | null
          credit_card_provider?: string | null
          id?: string
          infinitepay_client_id?: string | null
          infinitepay_client_secret?: string | null
          infinitepay_client_secret_set?: boolean
          infinitepay_enabled?: boolean | null
          infinitepay_handle?: string | null
          infinitepay_webhook_secret?: string | null
          infinitepay_webhook_secret_set?: boolean
          mercadopago_accepts_credit?: boolean | null
          mercadopago_accepts_pix?: boolean | null
          mercadopago_access_token?: string | null
          mercadopago_access_token_set?: boolean
          mercadopago_enabled?: boolean
          mercadopago_installments_free?: number | null
          mercadopago_pix_discount?: number | null
          mercadopago_public_key?: string | null
          mercadopago_webhook_secret?: string | null
          mercadopago_webhook_secret_set?: boolean
          pagbank_accepts_credit?: boolean | null
          pagbank_accepts_pix?: boolean | null
          pagbank_email?: string | null
          pagbank_enabled?: boolean
          pagbank_token?: string | null
          pagbank_token_set?: boolean
          pagbank_webhook_secret?: string | null
          pagbank_webhook_secret_set?: boolean
          pix_discount_percent?: number | null
          pix_enabled?: boolean | null
          pix_provider?: string | null
          stone_ton_enabled?: boolean | null
          stone_ton_merchant_id?: string | null
          stone_ton_public_key?: string | null
          stone_ton_secret_key?: string | null
          stone_ton_secret_key_set?: boolean
          updated_at?: string
          user_id?: string
          whatsapp_accepts_cash?: boolean | null
          whatsapp_accepts_credit?: boolean | null
          whatsapp_accepts_debit?: boolean | null
          whatsapp_accepts_pix?: boolean | null
          whatsapp_accepts_transfer?: boolean | null
          whatsapp_enabled?: boolean
          whatsapp_number?: string | null
        }
        Relationships: []
      }
      payments: {
        Row: {
          amount: number
          created_at: string
          gateway: string
          gateway_fee: number
          id: string
          invoice_id: string
          metadata: Json | null
          net_amount: number
          paid_at: string | null
          status: string
          transaction_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          gateway: string
          gateway_fee?: number
          id?: string
          invoice_id: string
          metadata?: Json | null
          net_amount: number
          paid_at?: string | null
          status?: string
          transaction_id?: string | null
          updated_at?: string
        }
        Update: {
          amount?: number
          created_at?: string
          gateway?: string
          gateway_fee?: number
          id?: string
          invoice_id?: string
          metadata?: Json | null
          net_amount?: number
          paid_at?: string | null
          status?: string
          transaction_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "payments_invoice_id_fkey"
            columns: ["invoice_id"]
            isOneToOne: false
            referencedRelation: "invoices"
            referencedColumns: ["id"]
          },
        ]
      }
      pix_payments: {
        Row: {
          amount: number
          created_at: string
          expires_at: string | null
          external_payment_id: string | null
          gateway: string
          id: string
          order_id: string
          paid_at: string | null
          qr_code: string | null
          qr_code_base64: string | null
          status: string
          store_owner_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          created_at?: string
          expires_at?: string | null
          external_payment_id?: string | null
          gateway: string
          id?: string
          order_id: string
          paid_at?: string | null
          qr_code?: string | null
          qr_code_base64?: string | null
          status?: string
          store_owner_id: string
          updated_at?: string
        }
        Update: {
          amount?: number
          created_at?: string
          expires_at?: string | null
          external_payment_id?: string | null
          gateway?: string
          id?: string
          order_id?: string
          paid_at?: string | null
          qr_code?: string | null
          qr_code_base64?: string | null
          status?: string
          store_owner_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "pix_payments_order_id_fkey"
            columns: ["order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      plan_contract_acceptances: {
        Row: {
          acceptance_statement_snapshot: string
          accepted_at: string
          accepted_by_profile_id: string | null
          accepted_by_profile_id_snapshot: string
          annual_discount_percent_snapshot: number
          billing_cycle: string
          brand_account_id: string
          brand_display_name_snapshot: string
          commercial_terms_hash: string
          contract_hash_snapshot: string
          contract_version_id: string
          created_at: string
          evidence_snapshot: NonNullable<Json>
          id: string
          ip_address: string | null
          monthly_price_snapshot: number
          plan_id_snapshot: string
          request_id: string | null
          user_agent: string | null
          version_label_snapshot: string
        }
        ComputedFields: never
        Insert: {
          acceptance_statement_snapshot: string
          accepted_at?: string
          accepted_by_profile_id?: string | null
          accepted_by_profile_id_snapshot: string
          annual_discount_percent_snapshot: number
          billing_cycle: string
          brand_account_id: string
          brand_display_name_snapshot: string
          commercial_terms_hash: string
          contract_hash_snapshot: string
          contract_version_id: string
          created_at?: string
          evidence_snapshot?: NonNullable<Json>
          id?: string
          ip_address?: string | null
          monthly_price_snapshot: number
          plan_id_snapshot: string
          request_id?: string | null
          user_agent?: string | null
          version_label_snapshot: string
        }
        Update: {
          acceptance_statement_snapshot?: string
          accepted_at?: string
          accepted_by_profile_id?: string | null
          accepted_by_profile_id_snapshot?: string
          annual_discount_percent_snapshot?: number
          billing_cycle?: string
          brand_account_id?: string
          brand_display_name_snapshot?: string
          commercial_terms_hash?: string
          contract_hash_snapshot?: string
          contract_version_id?: string
          created_at?: string
          evidence_snapshot?: NonNullable<Json>
          id?: string
          ip_address?: string | null
          monthly_price_snapshot?: number
          plan_id_snapshot?: string
          request_id?: string | null
          user_agent?: string | null
          version_label_snapshot?: string
        }
        Relationships: [
          {
            foreignKeyName: "plan_contract_acceptances_accepted_by_profile_id_fkey"
            columns: ["accepted_by_profile_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_acceptances_accepted_by_profile_id_fkey"
            columns: ["accepted_by_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_acceptances_accepted_by_profile_id_fkey"
            columns: ["accepted_by_profile_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_acceptances_accepted_by_profile_id_fkey"
            columns: ["accepted_by_profile_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_acceptances_brand_account_id_fkey"
            columns: ["brand_account_id"]
            isOneToOne: false
            referencedRelation: "brand_accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_acceptances_contract_version_id_fkey"
            columns: ["contract_version_id"]
            isOneToOne: false
            referencedRelation: "plan_contract_versions"
            referencedColumns: ["id"]
          },
        ]
      }
      plan_contract_settings: {
        Row: {
          current_version_id: string | null
          plan_id: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          current_version_id?: string | null
          plan_id: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          current_version_id?: string | null
          plan_id?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "plan_contract_settings_current_version_id_fkey"
            columns: ["current_version_id"]
            isOneToOne: false
            referencedRelation: "plan_contract_versions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_settings_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: true
            referencedRelation: "master_plans"
            referencedColumns: ["plan_id"]
          },
          {
            foreignKeyName: "plan_contract_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      plan_contract_versions: {
        Row: {
          acceptance_statement: string
          content_hash_sha256: string | null
          content_markdown: string
          created_at: string
          created_by: string | null
          id: string
          plan_id: string
          published_at: string | null
          published_by: string | null
          requires_reacceptance: boolean
          status: string
          title: string
          updated_at: string
          version_label: string
        }
        ComputedFields: never
        Insert: {
          acceptance_statement?: string
          content_hash_sha256?: string | null
          content_markdown?: string
          created_at?: string
          created_by?: string | null
          id?: string
          plan_id: string
          published_at?: string | null
          published_by?: string | null
          requires_reacceptance?: boolean
          status?: string
          title: string
          updated_at?: string
          version_label: string
        }
        Update: {
          acceptance_statement?: string
          content_hash_sha256?: string | null
          content_markdown?: string
          created_at?: string
          created_by?: string | null
          id?: string
          plan_id?: string
          published_at?: string | null
          published_by?: string | null
          requires_reacceptance?: boolean
          status?: string
          title?: string
          updated_at?: string
          version_label?: string
        }
        Relationships: [
          {
            foreignKeyName: "plan_contract_versions_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "master_plans"
            referencedColumns: ["plan_id"]
          },
          {
            foreignKeyName: "plan_contract_versions_published_by_fkey"
            columns: ["published_by"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_published_by_fkey"
            columns: ["published_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_published_by_fkey"
            columns: ["published_by"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "plan_contract_versions_published_by_fkey"
            columns: ["published_by"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      plan_trials: {
        Row: {
          base_plan: string
          converted_plan: string | null
          created_at: string
          end_reason: string | null
          ended_at: string | null
          ended_by: string | null
          ends_at: string
          granted_by: string | null
          id: string
          reason: string | null
          started_at: string
          status: string
          store_id: string
          trial_plan: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          base_plan: string
          converted_plan?: string | null
          created_at?: string
          end_reason?: string | null
          ended_at?: string | null
          ended_by?: string | null
          ends_at: string
          granted_by?: string | null
          id?: string
          reason?: string | null
          started_at?: string
          status?: string
          store_id: string
          trial_plan: string
          updated_at?: string
        }
        Update: {
          base_plan?: string
          converted_plan?: string | null
          created_at?: string
          end_reason?: string | null
          ended_at?: string | null
          ended_by?: string | null
          ends_at?: string
          granted_by?: string | null
          id?: string
          reason?: string | null
          started_at?: string
          status?: string
          store_id?: string
          trial_plan?: string
          updated_at?: string
        }
        Relationships: []
      }
      platform_email_settings: {
        Row: {
          allow_tenant_custom_smtp: boolean
          created_at: string
          id: string
          is_active: boolean | null
          provider: string
          reply_to: string
          sender_email: string
          sender_name: string
          smtp_host: string | null
          smtp_password: string | null
          smtp_port: number | null
          smtp_security: string | null
          smtp_user: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          allow_tenant_custom_smtp?: boolean
          created_at?: string
          id?: string
          is_active?: boolean | null
          provider?: string
          reply_to?: string
          sender_email?: string
          sender_name?: string
          smtp_host?: string | null
          smtp_password?: string | null
          smtp_port?: number | null
          smtp_security?: string | null
          smtp_user?: string | null
          updated_at?: string
        }
        Update: {
          allow_tenant_custom_smtp?: boolean
          created_at?: string
          id?: string
          is_active?: boolean | null
          provider?: string
          reply_to?: string
          sender_email?: string
          sender_name?: string
          smtp_host?: string | null
          smtp_password?: string | null
          smtp_port?: number | null
          smtp_security?: string | null
          smtp_user?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      platform_events: {
        Row: {
          created_at: string
          description: string
          event_type: string
          id: string
          metadata: Json | null
          severity: string
          subscriber_id: string | null
          title: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description: string
          event_type: string
          id?: string
          metadata?: Json | null
          severity?: string
          subscriber_id?: string | null
          title: string
        }
        Update: {
          created_at?: string
          description?: string
          event_type?: string
          id?: string
          metadata?: Json | null
          severity?: string
          subscriber_id?: string | null
          title?: string
        }
        Relationships: [
          {
            foreignKeyName: "platform_events_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "platform_events_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "platform_events_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "platform_events_subscriber_id_fkey"
            columns: ["subscriber_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      platform_settings: {
        Row: {
          created_at: string
          id: string
          setting_key: string
          setting_type: string | null
          setting_value: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          setting_key: string
          setting_type?: string | null
          setting_value?: string | null
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          setting_key?: string
          setting_type?: string | null
          setting_value?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      platform_stats: {
        Row: {
          active_subscriptions: number
          created_at: string
          id: string
          monthly_revenue: number
          snapshot_date: string
          total_revenue: number
          total_stores: number
          total_users: number
        }
        ComputedFields: never
        Insert: {
          active_subscriptions?: number
          created_at?: string
          id?: string
          monthly_revenue?: number
          snapshot_date?: string
          total_revenue?: number
          total_stores?: number
          total_users?: number
        }
        Update: {
          active_subscriptions?: number
          created_at?: string
          id?: string
          monthly_revenue?: number
          snapshot_date?: string
          total_revenue?: number
          total_stores?: number
          total_users?: number
        }
        Relationships: []
      }
      product_brands: {
        Row: {
          created_at: string
          id: string
          is_active: boolean
          logo_url: string | null
          name: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          is_active?: boolean
          logo_url?: string | null
          name: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          is_active?: boolean
          logo_url?: string | null
          name?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      product_categories: {
        Row: {
          created_at: string
          icon_url: string | null
          id: string
          is_active: boolean
          name: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          icon_url?: string | null
          id?: string
          is_active?: boolean
          name: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          icon_url?: string | null
          id?: string
          is_active?: boolean
          name?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      product_images: {
        Row: {
          created_at: string | null
          display_order: number | null
          id: string
          image_url: string
          product_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          display_order?: number | null
          id?: string
          image_url: string
          product_id: string
        }
        Update: {
          created_at?: string | null
          display_order?: number | null
          id?: string
          image_url?: string
          product_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_images_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_images_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      product_option_groups: {
        Row: {
          archived_at: string | null
          created_at: string
          id: string
          name: string
          position: number
          product_id: string
          store_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          created_at?: string
          id?: string
          name: string
          position?: number
          product_id: string
          store_id: string
          updated_at?: string
        }
        Update: {
          archived_at?: string | null
          created_at?: string
          id?: string
          name?: string
          position?: number
          product_id?: string
          store_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_option_groups_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_option_groups_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      product_option_values: {
        Row: {
          archived_at: string | null
          created_at: string
          id: string
          option_group_id: string
          position: number
          product_id: string
          store_id: string
          updated_at: string
          value: string
        }
        ComputedFields: never
        Insert: {
          archived_at?: string | null
          created_at?: string
          id?: string
          option_group_id: string
          position?: number
          product_id: string
          store_id: string
          updated_at?: string
          value: string
        }
        Update: {
          archived_at?: string | null
          created_at?: string
          id?: string
          option_group_id?: string
          position?: number
          product_id?: string
          store_id?: string
          updated_at?: string
          value?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_option_values_option_group_id_fkey"
            columns: ["option_group_id"]
            isOneToOne: false
            referencedRelation: "product_option_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_option_values_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_option_values_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      product_variant_values: {
        Row: {
          option_group_id: string
          option_value_id: string
          store_id: string
          variant_id: string
        }
        ComputedFields: never
        Insert: {
          option_group_id: string
          option_value_id: string
          store_id: string
          variant_id: string
        }
        Update: {
          option_group_id?: string
          option_value_id?: string
          store_id?: string
          variant_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_variant_values_option_group_id_fkey"
            columns: ["option_group_id"]
            isOneToOne: false
            referencedRelation: "product_option_groups"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_variant_values_option_value_id_fkey"
            columns: ["option_value_id"]
            isOneToOne: false
            referencedRelation: "product_option_values"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_variant_values_variant_id_fkey"
            columns: ["variant_id"]
            isOneToOne: false
            referencedRelation: "product_variants"
            referencedColumns: ["id"]
          },
        ]
      }
      product_variants: {
        Row: {
          active: boolean
          archived_at: string | null
          created_at: string
          id: string
          option_value_ids: string[]
          product_id: string
          seq: number
          sku: string
          stock_quantity: number
          store_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          archived_at?: string | null
          created_at?: string
          id?: string
          option_value_ids: string[]
          product_id: string
          seq: number
          sku: string
          stock_quantity?: number
          store_id: string
          updated_at?: string
        }
        Update: {
          active?: boolean
          archived_at?: string | null
          created_at?: string
          id?: string
          option_value_ids?: string[]
          product_id?: string
          seq?: number
          sku?: string
          stock_quantity?: number
          store_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "product_variants_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "product_variants_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      products: {
        Row: {
          brand_id: string | null
          category_id: string | null
          clone_job_id: string | null
          cloned_from_product_id: string | null
          created_at: string
          description: string | null
          height: number | null
          id: string
          image_adjustments: NonNullable<Json>
          image_url: string | null
          images: Json | null
          inactive_reason: string | null
          inventory_mode: string
          is_active: boolean
          is_featured: boolean | null
          is_new: boolean | null
          length: number | null
          name: string
          popularity_score: number
          price: number
          promotion_countdown_enabled: boolean
          promotion_countdown_ends_at: string | null
          promotion_countdown_text: string | null
          promotional_price: number | null
          sales_count: number
          shipping_weight: number | null
          stock: number
          updated_at: string
          user_id: string
          variant_seq: number
          variations: Json | null
          views_count: number
          was_active_before_plan_restriction: boolean
          weight: number | null
          width: number | null
        }
        ComputedFields: never
        Insert: {
          brand_id?: string | null
          category_id?: string | null
          clone_job_id?: string | null
          cloned_from_product_id?: string | null
          created_at?: string
          description?: string | null
          height?: number | null
          id?: string
          image_adjustments?: NonNullable<Json>
          image_url?: string | null
          images?: Json | null
          inactive_reason?: string | null
          inventory_mode?: string
          is_active?: boolean
          is_featured?: boolean | null
          is_new?: boolean | null
          length?: number | null
          name: string
          popularity_score?: number
          price: number
          promotion_countdown_enabled?: boolean
          promotion_countdown_ends_at?: string | null
          promotion_countdown_text?: string | null
          promotional_price?: number | null
          sales_count?: number
          shipping_weight?: number | null
          stock?: number
          updated_at?: string
          user_id: string
          variant_seq?: number
          variations?: Json | null
          views_count?: number
          was_active_before_plan_restriction?: boolean
          weight?: number | null
          width?: number | null
        }
        Update: {
          brand_id?: string | null
          category_id?: string | null
          clone_job_id?: string | null
          cloned_from_product_id?: string | null
          created_at?: string
          description?: string | null
          height?: number | null
          id?: string
          image_adjustments?: NonNullable<Json>
          image_url?: string | null
          images?: Json | null
          inactive_reason?: string | null
          inventory_mode?: string
          is_active?: boolean
          is_featured?: boolean | null
          is_new?: boolean | null
          length?: number | null
          name?: string
          popularity_score?: number
          price?: number
          promotion_countdown_enabled?: boolean
          promotion_countdown_ends_at?: string | null
          promotion_countdown_text?: string | null
          promotional_price?: number | null
          sales_count?: number
          shipping_weight?: number | null
          stock?: number
          updated_at?: string
          user_id?: string
          variant_seq?: number
          variations?: Json | null
          views_count?: number
          was_active_before_plan_restriction?: boolean
          weight?: number | null
          width?: number | null
        }
        Relationships: [
          {
            foreignKeyName: "products_brand_id_fkey"
            columns: ["brand_id"]
            isOneToOne: false
            referencedRelation: "product_brands"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "product_categories"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_clone_job_id_fkey"
            columns: ["clone_job_id"]
            isOneToOne: false
            referencedRelation: "store_clone_logs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_cloned_from_product_id_fkey"
            columns: ["cloned_from_product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_cloned_from_product_id_fkey"
            columns: ["cloned_from_product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          about_us_text: string | null
          about_us_title: string | null
          account_status: string
          account_status_updated_at: string | null
          addon_status: string | null
          address: string | null
          address_city: string | null
          address_complement: string | null
          address_neighborhood: string | null
          address_number: string | null
          address_state: string | null
          address_zip_code: string | null
          banner_desktop_url: string | null
          banner_desktop_urls: Json | null
          banner_mobile_url: string | null
          banner_mobile_urls: Json | null
          banner_rect_1_url: string | null
          banner_rect_2_url: string | null
          button_bg_color: string | null
          button_border_style: string | null
          button_text_color: string | null
          catalog_current_path: string | null
          catalog_current_url: string | null
          catalog_share_code: string | null
          catalog_share_image_url: string | null
          catalog_updated_at: string | null
          checkout_require_address: boolean | null
          checkout_require_cpf: boolean | null
          checkout_require_email: boolean | null
          checkout_require_payment_method: boolean | null
          checkout_require_personal_info: boolean | null
          city: string | null
          clone_type: string | null
          cloned_at: string | null
          cloned_from_profile_id: string | null
          content_banner_enabled: boolean | null
          content_banner_image_url: string | null
          content_banner_subtitle: string | null
          content_banner_subtitle_color: string | null
          content_banner_title: string | null
          content_banner_title_color: string | null
          content_banner_url: string | null
          content_banners: Json | null
          cpf_cnpj: string | null
          created_at: string
          deleted_at: string | null
          deleted_by: string | null
          delivery_option: string | null
          display_name: string | null
          email: string | null
          facebook_url: string | null
          font_family: string | null
          font_weight: number | null
          footer_bg_color: string | null
          footer_text_color: string | null
          free_shipping_minimum: number | null
          free_shipping_scope: string | null
          full_name: string
          header_logo_position: string | null
          home_video_description: string | null
          home_video_enabled: boolean | null
          home_video_id: string | null
          home_video_provider: string | null
          home_video_title: string | null
          home_video_url_original: string | null
          id: string
          instagram_url: string | null
          is_addon_store: boolean
          is_cloned_store: boolean
          is_maintenance_mode: boolean | null
          is_template_profile: boolean | null
          last_activity: string | null
          main_banner_content: Json | null
          merchant_city: string | null
          merchant_reference_cep: string | null
          merchant_state: string | null
          minibanner_1_img2_url: string | null
          minibanner_2_img2_url: string | null
          minimum_order_value: number | null
          parent_account_id: string | null
          phone: string | null
          pickup_address: string | null
          pickup_hours_saturday_end: string | null
          pickup_hours_saturday_start: string | null
          pickup_hours_weekday_end: string | null
          pickup_hours_weekday_start: string | null
          price_color: string | null
          primary_color: string | null
          product_border_style: string | null
          product_button_display: string | null
          product_image_format: string | null
          product_text_alignment: string | null
          return_policy_text: string | null
          reviews_section_title: string | null
          secondary_color: string | null
          selected_benefit_banners: Json | null
          shipping_fixed_fee: number | null
          shipping_free_minimum: number | null
          show_whatsapp_button: boolean | null
          source_template_id: string | null
          store_category: string | null
          store_description: string | null
          store_layout: string | null
          store_logo_url: string | null
          store_model: string
          store_name: string | null
          store_slug: string | null
          template_applied: boolean
          template_applied_at: string | null
          template_apply_error: string | null
          template_apply_status: string | null
          title_color: string | null
          topbar_bg_color: string | null
          topbar_enabled: boolean | null
          topbar_link_target: string | null
          topbar_link_type: string | null
          topbar_text: string | null
          topbar_text_color: string | null
          updated_at: string
          use_account_address_for_pickup: boolean | null
          whatsapp_number: string | null
          x_url: string | null
          youtube_url: string | null
        }
        ComputedFields: never
        Insert: {
          about_us_text?: string | null
          about_us_title?: string | null
          account_status?: string
          account_status_updated_at?: string | null
          addon_status?: string | null
          address?: string | null
          address_city?: string | null
          address_complement?: string | null
          address_neighborhood?: string | null
          address_number?: string | null
          address_state?: string | null
          address_zip_code?: string | null
          banner_desktop_url?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_url?: string | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          button_bg_color?: string | null
          button_border_style?: string | null
          button_text_color?: string | null
          catalog_current_path?: string | null
          catalog_current_url?: string | null
          catalog_share_code?: string | null
          catalog_share_image_url?: string | null
          catalog_updated_at?: string | null
          checkout_require_address?: boolean | null
          checkout_require_cpf?: boolean | null
          checkout_require_email?: boolean | null
          checkout_require_payment_method?: boolean | null
          checkout_require_personal_info?: boolean | null
          city?: string | null
          clone_type?: string | null
          cloned_at?: string | null
          cloned_from_profile_id?: string | null
          content_banner_enabled?: boolean | null
          content_banner_image_url?: string | null
          content_banner_subtitle?: string | null
          content_banner_subtitle_color?: string | null
          content_banner_title?: string | null
          content_banner_title_color?: string | null
          content_banner_url?: string | null
          content_banners?: Json | null
          cpf_cnpj?: string | null
          created_at?: string
          deleted_at?: string | null
          deleted_by?: string | null
          delivery_option?: string | null
          display_name?: string | null
          email?: string | null
          facebook_url?: string | null
          font_family?: string | null
          font_weight?: number | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          free_shipping_minimum?: number | null
          free_shipping_scope?: string | null
          full_name: string
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_provider?: string | null
          home_video_title?: string | null
          home_video_url_original?: string | null
          id: string
          instagram_url?: string | null
          is_addon_store?: boolean
          is_cloned_store?: boolean
          is_maintenance_mode?: boolean | null
          is_template_profile?: boolean | null
          last_activity?: string | null
          main_banner_content?: Json | null
          merchant_city?: string | null
          merchant_reference_cep?: string | null
          merchant_state?: string | null
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          minimum_order_value?: number | null
          parent_account_id?: string | null
          phone?: string | null
          pickup_address?: string | null
          pickup_hours_saturday_end?: string | null
          pickup_hours_saturday_start?: string | null
          pickup_hours_weekday_end?: string | null
          pickup_hours_weekday_start?: string | null
          price_color?: string | null
          primary_color?: string | null
          product_border_style?: string | null
          product_button_display?: string | null
          product_image_format?: string | null
          product_text_alignment?: string | null
          return_policy_text?: string | null
          reviews_section_title?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          shipping_fixed_fee?: number | null
          shipping_free_minimum?: number | null
          show_whatsapp_button?: boolean | null
          source_template_id?: string | null
          store_category?: string | null
          store_description?: string | null
          store_layout?: string | null
          store_logo_url?: string | null
          store_model?: string
          store_name?: string | null
          store_slug?: string | null
          template_applied?: boolean
          template_applied_at?: string | null
          template_apply_error?: string | null
          template_apply_status?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          updated_at?: string
          use_account_address_for_pickup?: boolean | null
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Update: {
          about_us_text?: string | null
          about_us_title?: string | null
          account_status?: string
          account_status_updated_at?: string | null
          addon_status?: string | null
          address?: string | null
          address_city?: string | null
          address_complement?: string | null
          address_neighborhood?: string | null
          address_number?: string | null
          address_state?: string | null
          address_zip_code?: string | null
          banner_desktop_url?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_url?: string | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          button_bg_color?: string | null
          button_border_style?: string | null
          button_text_color?: string | null
          catalog_current_path?: string | null
          catalog_current_url?: string | null
          catalog_share_code?: string | null
          catalog_share_image_url?: string | null
          catalog_updated_at?: string | null
          checkout_require_address?: boolean | null
          checkout_require_cpf?: boolean | null
          checkout_require_email?: boolean | null
          checkout_require_payment_method?: boolean | null
          checkout_require_personal_info?: boolean | null
          city?: string | null
          clone_type?: string | null
          cloned_at?: string | null
          cloned_from_profile_id?: string | null
          content_banner_enabled?: boolean | null
          content_banner_image_url?: string | null
          content_banner_subtitle?: string | null
          content_banner_subtitle_color?: string | null
          content_banner_title?: string | null
          content_banner_title_color?: string | null
          content_banner_url?: string | null
          content_banners?: Json | null
          cpf_cnpj?: string | null
          created_at?: string
          deleted_at?: string | null
          deleted_by?: string | null
          delivery_option?: string | null
          display_name?: string | null
          email?: string | null
          facebook_url?: string | null
          font_family?: string | null
          font_weight?: number | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          free_shipping_minimum?: number | null
          free_shipping_scope?: string | null
          full_name?: string
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_provider?: string | null
          home_video_title?: string | null
          home_video_url_original?: string | null
          id?: string
          instagram_url?: string | null
          is_addon_store?: boolean
          is_cloned_store?: boolean
          is_maintenance_mode?: boolean | null
          is_template_profile?: boolean | null
          last_activity?: string | null
          main_banner_content?: Json | null
          merchant_city?: string | null
          merchant_reference_cep?: string | null
          merchant_state?: string | null
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          minimum_order_value?: number | null
          parent_account_id?: string | null
          phone?: string | null
          pickup_address?: string | null
          pickup_hours_saturday_end?: string | null
          pickup_hours_saturday_start?: string | null
          pickup_hours_weekday_end?: string | null
          pickup_hours_weekday_start?: string | null
          price_color?: string | null
          primary_color?: string | null
          product_border_style?: string | null
          product_button_display?: string | null
          product_image_format?: string | null
          product_text_alignment?: string | null
          return_policy_text?: string | null
          reviews_section_title?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          shipping_fixed_fee?: number | null
          shipping_free_minimum?: number | null
          show_whatsapp_button?: boolean | null
          source_template_id?: string | null
          store_category?: string | null
          store_description?: string | null
          store_layout?: string | null
          store_logo_url?: string | null
          store_model?: string
          store_name?: string | null
          store_slug?: string | null
          template_applied?: boolean
          template_applied_at?: string | null
          template_apply_error?: string | null
          template_apply_status?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          updated_at?: string
          use_account_address_for_pickup?: boolean | null
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "profiles_cloned_from_profile_id_fkey"
            columns: ["cloned_from_profile_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_cloned_from_profile_id_fkey"
            columns: ["cloned_from_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_cloned_from_profile_id_fkey"
            columns: ["cloned_from_profile_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_cloned_from_profile_id_fkey"
            columns: ["cloned_from_profile_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_parent_account_id_fkey"
            columns: ["parent_account_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_parent_account_id_fkey"
            columns: ["parent_account_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_parent_account_id_fkey"
            columns: ["parent_account_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_parent_account_id_fkey"
            columns: ["parent_account_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_source_template_id_fkey"
            columns: ["source_template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      quote_items: {
        Row: {
          created_at: string
          id: string
          line_total: number
          name: string
          product_id: string | null
          quantity: number
          quote_id: string
          sku: string | null
          unit_price: number
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          line_total?: number
          name: string
          product_id?: string | null
          quantity?: number
          quote_id: string
          sku?: string | null
          unit_price?: number
        }
        Update: {
          created_at?: string
          id?: string
          line_total?: number
          name?: string
          product_id?: string | null
          quantity?: number
          quote_id?: string
          sku?: string | null
          unit_price?: number
        }
        Relationships: [
          {
            foreignKeyName: "quote_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "quote_items_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "quote_items_quote_id_fkey"
            columns: ["quote_id"]
            isOneToOne: false
            referencedRelation: "quotes"
            referencedColumns: ["id"]
          },
        ]
      }
      quote_public_links: {
        Row: {
          created_at: string
          expires_at: string | null
          id: string
          is_enabled: boolean
          public_token: string
          quote_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          expires_at?: string | null
          id?: string
          is_enabled?: boolean
          public_token?: string
          quote_id: string
        }
        Update: {
          created_at?: string
          expires_at?: string | null
          id?: string
          is_enabled?: boolean
          public_token?: string
          quote_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "quote_public_links_quote_id_fkey"
            columns: ["quote_id"]
            isOneToOne: false
            referencedRelation: "quotes"
            referencedColumns: ["id"]
          },
        ]
      }
      quotes: {
        Row: {
          converted_at: string | null
          converted_order_id: string | null
          created_at: string
          customer_email: string | null
          customer_id: string | null
          customer_name: string
          customer_phone: string | null
          delivery_address: string | null
          discount: number
          id: string
          issued_at: string
          notes: string | null
          payment_method_hint: string | null
          quote_number: string | null
          shipping_fee: number
          status: string
          store_owner_id: string
          subtotal: number
          total: number
          updated_at: string
          valid_until: string
        }
        ComputedFields: never
        Insert: {
          converted_at?: string | null
          converted_order_id?: string | null
          created_at?: string
          customer_email?: string | null
          customer_id?: string | null
          customer_name: string
          customer_phone?: string | null
          delivery_address?: string | null
          discount?: number
          id?: string
          issued_at?: string
          notes?: string | null
          payment_method_hint?: string | null
          quote_number?: string | null
          shipping_fee?: number
          status?: string
          store_owner_id: string
          subtotal?: number
          total?: number
          updated_at?: string
          valid_until?: string
        }
        Update: {
          converted_at?: string | null
          converted_order_id?: string | null
          created_at?: string
          customer_email?: string | null
          customer_id?: string | null
          customer_name?: string
          customer_phone?: string | null
          delivery_address?: string | null
          discount?: number
          id?: string
          issued_at?: string
          notes?: string | null
          payment_method_hint?: string | null
          quote_number?: string | null
          shipping_fee?: number
          status?: string
          store_owner_id?: string
          subtotal?: number
          total?: number
          updated_at?: string
          valid_until?: string
        }
        Relationships: [
          {
            foreignKeyName: "quotes_converted_order_id_fkey"
            columns: ["converted_order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "quotes_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      shipping_rules: {
        Row: {
          created_at: string
          id: string
          is_active: boolean
          rule_name: string
          scope_type: string
          scope_value: string
          shipping_fee: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          is_active?: boolean
          rule_name: string
          scope_type: string
          scope_value: string
          shipping_fee?: number
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          is_active?: boolean
          rule_name?: string
          scope_type?: string
          scope_value?: string
          shipping_fee?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
      store_asaas_accounts: {
        Row: {
          account_number: string | null
          api_key_fingerprint: string | null
          asaas_account_id: string | null
          bank_account_status: string | null
          commercial_status: string | null
          created_at: string
          creation_attempt_token: string | null
          creation_lease_expires_at: string | null
          document_status: string | null
          document_summary: NonNullable<Json>
          encrypted_api_key: string | null
          environment: string
          general_approval_status: string | null
          id: string
          last_error_code: string | null
          last_sync_at: string | null
          status: string
          status_revision: number
          store_id: string
          updated_at: string
          wallet_id: string | null
          webhook_token_hash: string | null
        }
        ComputedFields: never
        Insert: {
          account_number?: string | null
          api_key_fingerprint?: string | null
          asaas_account_id?: string | null
          bank_account_status?: string | null
          commercial_status?: string | null
          created_at?: string
          creation_attempt_token?: string | null
          creation_lease_expires_at?: string | null
          document_status?: string | null
          document_summary?: NonNullable<Json>
          encrypted_api_key?: string | null
          environment: string
          general_approval_status?: string | null
          id?: string
          last_error_code?: string | null
          last_sync_at?: string | null
          status?: string
          status_revision?: number
          store_id: string
          updated_at?: string
          wallet_id?: string | null
          webhook_token_hash?: string | null
        }
        Update: {
          account_number?: string | null
          api_key_fingerprint?: string | null
          asaas_account_id?: string | null
          bank_account_status?: string | null
          commercial_status?: string | null
          created_at?: string
          creation_attempt_token?: string | null
          creation_lease_expires_at?: string | null
          document_status?: string | null
          document_summary?: NonNullable<Json>
          encrypted_api_key?: string | null
          environment?: string
          general_approval_status?: string | null
          id?: string
          last_error_code?: string | null
          last_sync_at?: string | null
          status?: string
          status_revision?: number
          store_id?: string
          updated_at?: string
          wallet_id?: string | null
          webhook_token_hash?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "store_asaas_accounts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_accounts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_accounts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_accounts_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      store_asaas_customers: {
        Row: {
          asaas_customer_id: string | null
          attempt_token: string | null
          cpf_cnpj_normalized: string
          created_at: string
          customer_profile_id: string | null
          email: string | null
          environment: string
          external_reference: string
          id: string
          last_error_code: string | null
          lease_expires_at: string | null
          name: string
          phone: string | null
          reservation_state: string
          send_started_at: string | null
          store_asaas_account_id: string
          store_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          asaas_customer_id?: string | null
          attempt_token?: string | null
          cpf_cnpj_normalized: string
          created_at?: string
          customer_profile_id?: string | null
          email?: string | null
          environment: string
          external_reference?: string
          id?: string
          last_error_code?: string | null
          lease_expires_at?: string | null
          name: string
          phone?: string | null
          reservation_state?: string
          send_started_at?: string | null
          store_asaas_account_id: string
          store_id: string
          updated_at?: string
        }
        Update: {
          asaas_customer_id?: string | null
          attempt_token?: string | null
          cpf_cnpj_normalized?: string
          created_at?: string
          customer_profile_id?: string | null
          email?: string | null
          environment?: string
          external_reference?: string
          id?: string
          last_error_code?: string | null
          lease_expires_at?: string | null
          name?: string
          phone?: string | null
          reservation_state?: string
          send_started_at?: string | null
          store_asaas_account_id?: string
          store_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "store_asaas_customers_account_tenant_fkey"
            columns: ["store_asaas_account_id", "store_id", "environment"]
            isOneToOne: false
            referencedRelation: "store_asaas_accounts"
            referencedColumns: ["id", "store_id", "environment"]
          },
          {
            foreignKeyName: "store_asaas_customers_customer_profile_id_fkey"
            columns: ["customer_profile_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_customers_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_customers_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_customers_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_asaas_customers_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      store_charges: {
        Row: {
          asaas_payment_id: string | null
          attempt_token: string | null
          bank_slip_cancelled_at: string | null
          bank_slip_url: string | null
          bar_code: string | null
          billing_type: string
          cancelled_at: string | null
          confirmed_at: string | null
          created_at: string
          currency: string
          customer_profile_id: string | null
          due_date: string
          environment: string
          external_reference: string
          fee_amount: number | null
          id: string
          identification_field: string | null
          invoice_url: string | null
          last_error_code: string | null
          lease_expires_at: string | null
          net_value: number | null
          order_id: string
          order_sync_code: string | null
          order_sync_status: string | null
          order_synced_at: string | null
          original_due_date: string
          original_value: number
          paid_value: number | null
          provider: string
          provider_removal_event_at: string | null
          provider_state_at: string | null
          provider_state_revision: number
          provider_status: string | null
          reconciliation_ticket_at: string | null
          refunded_at: string | null
          refunded_value: number | null
          reservation_state: string
          reserved_by: string
          send_started_at: string | null
          settled_at: string | null
          split_value: number | null
          status: string
          store_asaas_account_id: string
          store_asaas_customer_id: string
          store_id: string
          updated_at: string
          value: number
        }
        ComputedFields: never
        Insert: {
          asaas_payment_id?: string | null
          attempt_token?: string | null
          bank_slip_cancelled_at?: string | null
          bank_slip_url?: string | null
          bar_code?: string | null
          billing_type: string
          cancelled_at?: string | null
          confirmed_at?: string | null
          created_at?: string
          currency?: string
          customer_profile_id?: string | null
          due_date: string
          environment: string
          external_reference: string
          fee_amount?: number | null
          id?: string
          identification_field?: string | null
          invoice_url?: string | null
          last_error_code?: string | null
          lease_expires_at?: string | null
          net_value?: number | null
          order_id: string
          order_sync_code?: string | null
          order_sync_status?: string | null
          order_synced_at?: string | null
          original_due_date: string
          original_value: number
          paid_value?: number | null
          provider?: string
          provider_removal_event_at?: string | null
          provider_state_at?: string | null
          provider_state_revision?: number
          provider_status?: string | null
          reconciliation_ticket_at?: string | null
          refunded_at?: string | null
          refunded_value?: number | null
          reservation_state?: string
          reserved_by: string
          send_started_at?: string | null
          settled_at?: string | null
          split_value?: number | null
          status?: string
          store_asaas_account_id: string
          store_asaas_customer_id: string
          store_id: string
          updated_at?: string
          value: number
        }
        Update: {
          asaas_payment_id?: string | null
          attempt_token?: string | null
          bank_slip_cancelled_at?: string | null
          bank_slip_url?: string | null
          bar_code?: string | null
          billing_type?: string
          cancelled_at?: string | null
          confirmed_at?: string | null
          created_at?: string
          currency?: string
          customer_profile_id?: string | null
          due_date?: string
          environment?: string
          external_reference?: string
          fee_amount?: number | null
          id?: string
          identification_field?: string | null
          invoice_url?: string | null
          last_error_code?: string | null
          lease_expires_at?: string | null
          net_value?: number | null
          order_id?: string
          order_sync_code?: string | null
          order_sync_status?: string | null
          order_synced_at?: string | null
          original_due_date?: string
          original_value?: number
          paid_value?: number | null
          provider?: string
          provider_removal_event_at?: string | null
          provider_state_at?: string | null
          provider_state_revision?: number
          provider_status?: string | null
          reconciliation_ticket_at?: string | null
          refunded_at?: string | null
          refunded_value?: number | null
          reservation_state?: string
          reserved_by?: string
          send_started_at?: string | null
          settled_at?: string | null
          split_value?: number | null
          status?: string
          store_asaas_account_id?: string
          store_asaas_customer_id?: string
          store_id?: string
          updated_at?: string
          value?: number
        }
        Relationships: [
          {
            foreignKeyName: "store_charges_account_tenant_fkey"
            columns: ["store_asaas_account_id", "store_id", "environment"]
            isOneToOne: false
            referencedRelation: "store_asaas_accounts"
            referencedColumns: ["id", "store_id", "environment"]
          },
          {
            foreignKeyName: "store_charges_customer_profile_id_fkey"
            columns: ["customer_profile_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_charges_order_store_fkey"
            columns: ["order_id", "store_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id", "store_owner_id"]
          },
          {
            foreignKeyName: "store_charges_payer_tenant_account_fkey"
            columns: [
              "store_asaas_customer_id",
              "store_id",
              "environment",
              "store_asaas_account_id",
            ]
            isOneToOne: false
            referencedRelation: "store_asaas_customers"
            referencedColumns: [
              "id",
              "store_id",
              "environment",
              "store_asaas_account_id",
            ]
          },
          {
            foreignKeyName: "store_charges_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_charges_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_charges_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_charges_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      store_clone_logs: {
        Row: {
          admin_user_id: string | null
          brands_copied: number
          categories_copied: number
          clone_batch_size: number
          clone_batches_processed: number
          clone_last_product_cursor: string | null
          clone_phase: string
          clone_type: string | null
          cloned_brands_count: number
          cloned_categories_count: number
          cloned_email: string | null
          cloned_images_count: number
          cloned_products_count: number
          cloned_profile_id: string | null
          cloned_store_name: string | null
          cloned_store_slug: string | null
          created_at: string
          current_entitlement_plan_id: string | null
          error_message: string | null
          id: string
          idempotency_key: string | null
          images_copied: number
          integrity_report: NonNullable<Json>
          intended_plan_id: string | null
          options: NonNullable<Json>
          pending_plan_id: string | null
          products_copied: number
          products_deactivated_by_plan: number | null
          request_id: string | null
          reset_link: string | null
          source_brands_count: number
          source_categories_count: number
          source_images_count: number
          source_plan_id: string | null
          source_products_count: number
          source_profile_id: string | null
          source_store_name: string | null
          status: string
          subscription_status: string | null
          temporary_password: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          admin_user_id?: string | null
          brands_copied?: number
          categories_copied?: number
          clone_batch_size?: number
          clone_batches_processed?: number
          clone_last_product_cursor?: string | null
          clone_phase?: string
          clone_type?: string | null
          cloned_brands_count?: number
          cloned_categories_count?: number
          cloned_email?: string | null
          cloned_images_count?: number
          cloned_products_count?: number
          cloned_profile_id?: string | null
          cloned_store_name?: string | null
          cloned_store_slug?: string | null
          created_at?: string
          current_entitlement_plan_id?: string | null
          error_message?: string | null
          id?: string
          idempotency_key?: string | null
          images_copied?: number
          integrity_report?: NonNullable<Json>
          intended_plan_id?: string | null
          options?: NonNullable<Json>
          pending_plan_id?: string | null
          products_copied?: number
          products_deactivated_by_plan?: number | null
          request_id?: string | null
          reset_link?: string | null
          source_brands_count?: number
          source_categories_count?: number
          source_images_count?: number
          source_plan_id?: string | null
          source_products_count?: number
          source_profile_id?: string | null
          source_store_name?: string | null
          status?: string
          subscription_status?: string | null
          temporary_password?: string | null
          updated_at?: string
        }
        Update: {
          admin_user_id?: string | null
          brands_copied?: number
          categories_copied?: number
          clone_batch_size?: number
          clone_batches_processed?: number
          clone_last_product_cursor?: string | null
          clone_phase?: string
          clone_type?: string | null
          cloned_brands_count?: number
          cloned_categories_count?: number
          cloned_email?: string | null
          cloned_images_count?: number
          cloned_products_count?: number
          cloned_profile_id?: string | null
          cloned_store_name?: string | null
          cloned_store_slug?: string | null
          created_at?: string
          current_entitlement_plan_id?: string | null
          error_message?: string | null
          id?: string
          idempotency_key?: string | null
          images_copied?: number
          integrity_report?: NonNullable<Json>
          intended_plan_id?: string | null
          options?: NonNullable<Json>
          pending_plan_id?: string | null
          products_copied?: number
          products_deactivated_by_plan?: number | null
          request_id?: string | null
          reset_link?: string | null
          source_brands_count?: number
          source_categories_count?: number
          source_images_count?: number
          source_plan_id?: string | null
          source_products_count?: number
          source_profile_id?: string | null
          source_store_name?: string | null
          status?: string
          subscription_status?: string | null
          temporary_password?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "store_clone_logs_cloned_profile_id_fkey"
            columns: ["cloned_profile_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_cloned_profile_id_fkey"
            columns: ["cloned_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_cloned_profile_id_fkey"
            columns: ["cloned_profile_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_cloned_profile_id_fkey"
            columns: ["cloned_profile_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_clone_logs_source_profile_id_fkey"
            columns: ["source_profile_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      store_customers: {
        Row: {
          created_at: string
          customer_code: string | null
          customer_id: string
          deactivated_at: string | null
          deactivated_by_system: boolean
          deactivation_reason: string | null
          first_order_at: string | null
          id: string
          is_active: boolean
          is_incomplete: boolean
          last_order_at: string | null
          origin: string
          source_order_id: string | null
          store_owner_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          customer_code?: string | null
          customer_id: string
          deactivated_at?: string | null
          deactivated_by_system?: boolean
          deactivation_reason?: string | null
          first_order_at?: string | null
          id?: string
          is_active?: boolean
          is_incomplete?: boolean
          last_order_at?: string | null
          origin?: string
          source_order_id?: string | null
          store_owner_id: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          customer_code?: string | null
          customer_id?: string
          deactivated_at?: string | null
          deactivated_by_system?: boolean
          deactivation_reason?: string | null
          first_order_at?: string | null
          id?: string
          is_active?: boolean
          is_incomplete?: boolean
          last_order_at?: string | null
          origin?: string
          source_order_id?: string | null
          store_owner_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "store_customers_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "customer_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_customers_source_order_id_fkey"
            columns: ["source_order_id"]
            isOneToOne: false
            referencedRelation: "orders"
            referencedColumns: ["id"]
          },
        ]
      }
      store_events: {
        Row: {
          created_at: string
          event_type: string
          id: string
          product_id: string | null
          session_id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_type: string
          id?: string
          product_id?: string | null
          session_id: string
          store_id: string
        }
        Update: {
          created_at?: string
          event_type?: string
          id?: string
          product_id?: string | null
          session_id?: string
          store_id?: string
        }
        Relationships: []
      }
      store_onboarding_events: {
        Row: {
          created_at: string
          event_type: string
          id: string
          metadata: NonNullable<Json>
          step: string | null
          store_id: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_type: string
          id?: string
          metadata?: NonNullable<Json>
          step?: string | null
          store_id: string
          user_id?: string | null
        }
        Update: {
          created_at?: string
          event_type?: string
          id?: string
          metadata?: NonNullable<Json>
          step?: string | null
          store_id?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "store_onboarding_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_onboarding_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_onboarding_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_onboarding_events_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      store_onboarding_state: {
        Row: {
          ai_enabled_at: string | null
          ai_enabled_by: string | null
          ai_image_enabled: boolean
          applied_layout_id: string | null
          applied_palette_id: string | null
          blocking_enabled: boolean
          brand_analyzed_at: string | null
          brand_confidence: number | null
          brand_model: string | null
          brand_profile: Json | null
          brand_provider: string | null
          brand_status: string
          business_context: string | null
          classification: string
          completed_at: string | null
          completion_snapshot: NonNullable<Json>
          context_hash: string | null
          created_at: string
          current_step: string | null
          identity_applications_count: number
          identity_applied_at: string | null
          last_activity_at: string | null
          last_completed_step: string | null
          manual_exempt: boolean
          onboarding_completed: boolean
          onboarding_required: boolean
          onboarding_source: string | null
          progress_percent: number
          recommended_layout_id: string | null
          recommended_palette_id: string | null
          started_at: string | null
          steps_status: NonNullable<Json>
          store_id: string
          updated_at: string
          user_id: string
          version: number
        }
        ComputedFields: never
        Insert: {
          ai_enabled_at?: string | null
          ai_enabled_by?: string | null
          ai_image_enabled?: boolean
          applied_layout_id?: string | null
          applied_palette_id?: string | null
          blocking_enabled?: boolean
          brand_analyzed_at?: string | null
          brand_confidence?: number | null
          brand_model?: string | null
          brand_profile?: Json | null
          brand_provider?: string | null
          brand_status?: string
          business_context?: string | null
          classification?: string
          completed_at?: string | null
          completion_snapshot?: NonNullable<Json>
          context_hash?: string | null
          created_at?: string
          current_step?: string | null
          identity_applications_count?: number
          identity_applied_at?: string | null
          last_activity_at?: string | null
          last_completed_step?: string | null
          manual_exempt?: boolean
          onboarding_completed?: boolean
          onboarding_required?: boolean
          onboarding_source?: string | null
          progress_percent?: number
          recommended_layout_id?: string | null
          recommended_palette_id?: string | null
          started_at?: string | null
          steps_status?: NonNullable<Json>
          store_id: string
          updated_at?: string
          user_id: string
          version?: number
        }
        Update: {
          ai_enabled_at?: string | null
          ai_enabled_by?: string | null
          ai_image_enabled?: boolean
          applied_layout_id?: string | null
          applied_palette_id?: string | null
          blocking_enabled?: boolean
          brand_analyzed_at?: string | null
          brand_confidence?: number | null
          brand_model?: string | null
          brand_profile?: Json | null
          brand_provider?: string | null
          brand_status?: string
          business_context?: string | null
          classification?: string
          completed_at?: string | null
          completion_snapshot?: NonNullable<Json>
          context_hash?: string | null
          created_at?: string
          current_step?: string | null
          identity_applications_count?: number
          identity_applied_at?: string | null
          last_activity_at?: string | null
          last_completed_step?: string | null
          manual_exempt?: boolean
          onboarding_completed?: boolean
          onboarding_required?: boolean
          onboarding_source?: string | null
          progress_percent?: number
          recommended_layout_id?: string | null
          recommended_palette_id?: string | null
          started_at?: string | null
          steps_status?: NonNullable<Json>
          store_id?: string
          updated_at?: string
          user_id?: string
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "store_onboarding_state_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_onboarding_state_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_onboarding_state_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_onboarding_state_store_id_fkey"
            columns: ["store_id"]
            isOneToOne: true
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      store_product_views: {
        Row: {
          created_at: string
          event_type: string
          id: string
          product_id: string
          store_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_type?: string
          id?: string
          product_id: string
          store_id: string
        }
        Update: {
          created_at?: string
          event_type?: string
          id?: string
          product_id?: string
          store_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "store_product_views_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_product_views_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      store_referrals: {
        Row: {
          created_at: string
          id: string
          inviter_store_id: string
          new_store_id: string
          template_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          inviter_store_id: string
          new_store_id: string
          template_id?: string | null
        }
        Update: {
          created_at?: string
          id?: string
          inviter_store_id?: string
          new_store_id?: string
          template_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "store_referrals_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      store_reviews: {
        Row: {
          comment: string
          created_at: string
          customer_city: string
          customer_name: string
          display_order: number
          id: string
          is_verified: boolean
          product_id: string | null
          stars: number
          store_owner_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          comment: string
          created_at?: string
          customer_city: string
          customer_name: string
          display_order?: number
          id?: string
          is_verified?: boolean
          product_id?: string | null
          stars?: number
          store_owner_id: string
          updated_at?: string
        }
        Update: {
          comment?: string
          created_at?: string
          customer_city?: string
          customer_name?: string
          display_order?: number
          id?: string
          is_verified?: boolean
          product_id?: string | null
          stars?: number
          store_owner_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "store_reviews_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "products"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "store_reviews_product_id_fkey"
            columns: ["product_id"]
            isOneToOne: false
            referencedRelation: "public_store_products"
            referencedColumns: ["id"]
          },
        ]
      }
      subscription_plans: {
        Row: {
          created_at: string
          description: string | null
          features: Json | null
          id: string
          interval: string
          is_active: boolean
          name: string
          order_limit: number
          price: number
          product_limit: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          features?: Json | null
          id?: string
          interval: string
          is_active?: boolean
          name: string
          order_limit?: number
          price: number
          product_limit?: number
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          features?: Json | null
          id?: string
          interval?: string
          is_active?: boolean
          name?: string
          order_limit?: number
          price?: number
          product_limit?: number
          updated_at?: string
        }
        Relationships: []
      }
      subscriptions: {
        Row: {
          cancel_at_period_end: boolean
          created_at: string
          current_period_end: string
          current_period_start: string
          id: string
          internal_notes: string | null
          no_charge: boolean | null
          plan_id: string | null
          status: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          cancel_at_period_end?: boolean
          created_at?: string
          current_period_end: string
          current_period_start?: string
          id?: string
          internal_notes?: string | null
          no_charge?: boolean | null
          plan_id?: string | null
          status?: string
          updated_at?: string
          user_id: string
        }
        Update: {
          cancel_at_period_end?: boolean
          created_at?: string
          current_period_end?: string
          current_period_start?: string
          id?: string
          internal_notes?: string | null
          no_charge?: boolean | null
          plan_id?: string | null
          status?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "subscriptions_plan_id_fkey"
            columns: ["plan_id"]
            isOneToOne: false
            referencedRelation: "subscription_plans"
            referencedColumns: ["id"]
          },
        ]
      }
      support_channels: {
        Row: {
          channel_name: string
          channel_type: string
          created_at: string
          default_message: string | null
          id: string
          is_active: boolean | null
          operating_hours: string | null
          phone_number: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          channel_name: string
          channel_type?: string
          created_at?: string
          default_message?: string | null
          id?: string
          is_active?: boolean | null
          operating_hours?: string | null
          phone_number?: string | null
          updated_at?: string
        }
        Update: {
          channel_name?: string
          channel_type?: string
          created_at?: string
          default_message?: string | null
          id?: string
          is_active?: boolean | null
          operating_hours?: string | null
          phone_number?: string | null
          updated_at?: string
        }
        Relationships: []
      }
      support_tickets: {
        Row: {
          assigned_to: string | null
          category: string
          closed_at: string | null
          created_at: string
          customer_id: string
          description: string
          id: string
          priority: string
          status: string
          subject: string
          ticket_number: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          assigned_to?: string | null
          category: string
          closed_at?: string | null
          created_at?: string
          customer_id: string
          description: string
          id?: string
          priority?: string
          status?: string
          subject: string
          ticket_number: string
          updated_at?: string
        }
        Update: {
          assigned_to?: string | null
          category?: string
          closed_at?: string | null
          created_at?: string
          customer_id?: string
          description?: string
          id?: string
          priority?: string
          status?: string
          subject?: string
          ticket_number?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "support_tickets_assigned_to_fkey"
            columns: ["assigned_to"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_assigned_to_fkey"
            columns: ["assigned_to"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_assigned_to_fkey"
            columns: ["assigned_to"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_assigned_to_fkey"
            columns: ["assigned_to"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "support_tickets_customer_id_fkey"
            columns: ["customer_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      template_click_events: {
        Row: {
          counted: boolean | null
          created_at: string
          id: string
          ip_address: string | null
          is_bot: boolean | null
          session_id: string | null
          template_id: string
          user_agent: string | null
        }
        ComputedFields: never
        Insert: {
          counted?: boolean | null
          created_at?: string
          id?: string
          ip_address?: string | null
          is_bot?: boolean | null
          session_id?: string | null
          template_id: string
          user_agent?: string | null
        }
        Update: {
          counted?: boolean | null
          created_at?: string
          id?: string
          ip_address?: string | null
          is_bot?: boolean | null
          session_id?: string | null
          template_id?: string
          user_agent?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "template_click_events_template_id_fkey"
            columns: ["template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      tenant_email_dns_records: {
        Row: {
          created_at: string
          id: string
          record_comment: string | null
          record_content: string
          record_id_cloudflare: string
          record_name: string
          record_type: string
          tenant_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          record_comment?: string | null
          record_content: string
          record_id_cloudflare: string
          record_name: string
          record_type: string
          tenant_id: string
        }
        Update: {
          created_at?: string
          id?: string
          record_comment?: string | null
          record_content?: string
          record_id_cloudflare?: string
          record_name?: string
          record_type?: string
          tenant_id?: string
        }
        Relationships: []
      }
      tenant_email_metrics: {
        Row: {
          blocked_reason: string | null
          bounce_rate: number
          created_at: string
          emails_last_day: number
          emails_last_hour: number
          error_rate: number
          id: string
          last_day_reset_at: string
          last_email_sent_at: string | null
          last_hour_reset_at: string
          status: string
          tenant_id: string
          total_bounces: number
          total_errors: number
          total_sent: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          blocked_reason?: string | null
          bounce_rate?: number
          created_at?: string
          emails_last_day?: number
          emails_last_hour?: number
          error_rate?: number
          id?: string
          last_day_reset_at?: string
          last_email_sent_at?: string | null
          last_hour_reset_at?: string
          status?: string
          tenant_id: string
          total_bounces?: number
          total_errors?: number
          total_sent?: number
          updated_at?: string
        }
        Update: {
          blocked_reason?: string | null
          bounce_rate?: number
          created_at?: string
          emails_last_day?: number
          emails_last_hour?: number
          error_rate?: number
          id?: string
          last_day_reset_at?: string
          last_email_sent_at?: string | null
          last_hour_reset_at?: string
          status?: string
          tenant_id?: string
          total_bounces?: number
          total_errors?: number
          total_sent?: number
          updated_at?: string
        }
        Relationships: []
      }
      tenant_email_settings: {
        Row: {
          cloudflare_zone_id: string | null
          created_at: string
          dkim_record: string | null
          dkim_verified: boolean | null
          dmarc_record: string | null
          dmarc_verified: boolean | null
          domain_status: string
          email_domain: string | null
          id: string
          is_smtp_validated: boolean
          last_test_error: string | null
          last_test_status: string | null
          last_tested_at: string | null
          last_verification_at: string | null
          reply_to: string | null
          sender_email: string
          sender_name: string
          smtp_host: string | null
          smtp_mode: string
          smtp_password: string | null
          smtp_password_set: boolean
          smtp_port: number | null
          smtp_security: string | null
          smtp_user: string | null
          spf_record: string | null
          spf_verified: boolean | null
          tenant_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          cloudflare_zone_id?: string | null
          created_at?: string
          dkim_record?: string | null
          dkim_verified?: boolean | null
          dmarc_record?: string | null
          dmarc_verified?: boolean | null
          domain_status?: string
          email_domain?: string | null
          id?: string
          is_smtp_validated?: boolean
          last_test_error?: string | null
          last_test_status?: string | null
          last_tested_at?: string | null
          last_verification_at?: string | null
          reply_to?: string | null
          sender_email?: string
          sender_name?: string
          smtp_host?: string | null
          smtp_mode?: string
          smtp_password?: string | null
          smtp_password_set?: boolean
          smtp_port?: number | null
          smtp_security?: string | null
          smtp_user?: string | null
          spf_record?: string | null
          spf_verified?: boolean | null
          tenant_id: string
          updated_at?: string
        }
        Update: {
          cloudflare_zone_id?: string | null
          created_at?: string
          dkim_record?: string | null
          dkim_verified?: boolean | null
          dmarc_record?: string | null
          dmarc_verified?: boolean | null
          domain_status?: string
          email_domain?: string | null
          id?: string
          is_smtp_validated?: boolean
          last_test_error?: string | null
          last_test_status?: string | null
          last_tested_at?: string | null
          last_verification_at?: string | null
          reply_to?: string | null
          sender_email?: string
          sender_name?: string
          smtp_host?: string | null
          smtp_mode?: string
          smtp_password?: string | null
          smtp_password_set?: boolean
          smtp_port?: number | null
          smtp_security?: string | null
          smtp_user?: string | null
          spf_record?: string | null
          spf_verified?: boolean | null
          tenant_id?: string
          updated_at?: string
        }
        Relationships: []
      }
      tenant_email_templates: {
        Row: {
          created_at: string
          event_key: string
          html_body: string
          id: string
          is_enabled: boolean
          subject: string
          tenant_id: string
          text_body: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          event_key: string
          html_body?: string
          id?: string
          is_enabled?: boolean
          subject?: string
          tenant_id: string
          text_body?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          event_key?: string
          html_body?: string
          id?: string
          is_enabled?: boolean
          subject?: string
          tenant_id?: string
          text_body?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tenant_email_templates_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tenant_email_templates_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tenant_email_templates_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tenant_email_templates_tenant_id_fkey"
            columns: ["tenant_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      ticket_landing_responses: {
        Row: {
          assunto: string
          created_at: string
          email_destinatario: string | null
          email_queue_id: string | null
          enviado_em: string | null
          enviado_por: string | null
          erro_envio: string | null
          id: string
          idempotency_key: string | null
          mensagem: string
          status_envio: string | null
          ticket_id: string
          tipo: string
        }
        ComputedFields: never
        Insert: {
          assunto: string
          created_at?: string
          email_destinatario?: string | null
          email_queue_id?: string | null
          enviado_em?: string | null
          enviado_por?: string | null
          erro_envio?: string | null
          id?: string
          idempotency_key?: string | null
          mensagem: string
          status_envio?: string | null
          ticket_id: string
          tipo?: string
        }
        Update: {
          assunto?: string
          created_at?: string
          email_destinatario?: string | null
          email_queue_id?: string | null
          enviado_em?: string | null
          enviado_por?: string | null
          erro_envio?: string | null
          id?: string
          idempotency_key?: string | null
          mensagem?: string
          status_envio?: string | null
          ticket_id?: string
          tipo?: string
        }
        Relationships: [
          {
            foreignKeyName: "ticket_landing_responses_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: false
            referencedRelation: "tickets_landing_page"
            referencedColumns: ["id"]
          },
        ]
      }
      ticket_messages: {
        Row: {
          attachments: Json | null
          created_at: string
          id: string
          is_internal: boolean
          message: string
          sender_id: string
          ticket_id: string
        }
        ComputedFields: never
        Insert: {
          attachments?: Json | null
          created_at?: string
          id?: string
          is_internal?: boolean
          message: string
          sender_id: string
          ticket_id: string
        }
        Update: {
          attachments?: Json | null
          created_at?: string
          id?: string
          is_internal?: boolean
          message?: string
          sender_id?: string
          ticket_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "ticket_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ticket_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ticket_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ticket_messages_sender_id_fkey"
            columns: ["sender_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "ticket_messages_ticket_id_fkey"
            columns: ["ticket_id"]
            isOneToOne: false
            referencedRelation: "support_tickets"
            referencedColumns: ["id"]
          },
        ]
      }
      tickets_landing_page: {
        Row: {
          canal_origem: string
          categoria: string
          cpf_cnpj: string | null
          created_at: string
          email: string
          empresa: string | null
          id: string
          ip_address: string | null
          loja_url_ou_nome: string | null
          mensagem: string
          nome: string
          notas_internas: string | null
          prioridade: string
          protocolo: string
          responsavel: string | null
          status: string
          tipo_problema: string | null
          updated_at: string
          user_agent: string | null
        }
        ComputedFields: never
        Insert: {
          canal_origem?: string
          categoria: string
          cpf_cnpj?: string | null
          created_at?: string
          email: string
          empresa?: string | null
          id?: string
          ip_address?: string | null
          loja_url_ou_nome?: string | null
          mensagem: string
          nome: string
          notas_internas?: string | null
          prioridade?: string
          protocolo: string
          responsavel?: string | null
          status?: string
          tipo_problema?: string | null
          updated_at?: string
          user_agent?: string | null
        }
        Update: {
          canal_origem?: string
          categoria?: string
          cpf_cnpj?: string | null
          created_at?: string
          email?: string
          empresa?: string | null
          id?: string
          ip_address?: string | null
          loja_url_ou_nome?: string | null
          mensagem?: string
          nome?: string
          notas_internas?: string | null
          prioridade?: string
          protocolo?: string
          responsavel?: string | null
          status?: string
          tipo_problema?: string | null
          updated_at?: string
          user_agent?: string | null
        }
        Relationships: []
      }
      user_roles: {
        Row: {
          id: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          role: Database["public"]["Enums"]["app_role"]
          user_id: string
        }
        Update: {
          id?: string
          role?: Database["public"]["Enums"]["app_role"]
          user_id?: string
        }
        Relationships: []
      }
      vm_dashboard_banner_events: {
        Row: {
          banner_id: string
          created_at: string
          event_type: Database["public"]["Enums"]["banner_event_type"]
          id: string
          merchant_id: string
          meta: Json | null
        }
        ComputedFields: never
        Insert: {
          banner_id: string
          created_at?: string
          event_type: Database["public"]["Enums"]["banner_event_type"]
          id?: string
          merchant_id: string
          meta?: Json | null
        }
        Update: {
          banner_id?: string
          created_at?: string
          event_type?: Database["public"]["Enums"]["banner_event_type"]
          id?: string
          merchant_id?: string
          meta?: Json | null
        }
        Relationships: [
          {
            foreignKeyName: "vm_dashboard_banner_events_banner_id_fkey"
            columns: ["banner_id"]
            isOneToOne: false
            referencedRelation: "vm_dashboard_banners"
            referencedColumns: ["id"]
          },
        ]
      }
      vm_dashboard_banners: {
        Row: {
          badge_text: string | null
          badge_type: Database["public"]["Enums"]["banner_badge_type"] | null
          created_at: string
          created_by: string | null
          ends_at: string | null
          external_url: string | null
          id: string
          image_desktop_url: string
          image_mobile_url: string | null
          internal_route: string | null
          is_sponsored: boolean
          link_type: Database["public"]["Enums"]["banner_link_type"]
          open_in_new_tab: boolean
          priority: number
          starts_at: string | null
          status: Database["public"]["Enums"]["banner_status"]
          subtitle: string | null
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          badge_text?: string | null
          badge_type?: Database["public"]["Enums"]["banner_badge_type"] | null
          created_at?: string
          created_by?: string | null
          ends_at?: string | null
          external_url?: string | null
          id?: string
          image_desktop_url: string
          image_mobile_url?: string | null
          internal_route?: string | null
          is_sponsored?: boolean
          link_type?: Database["public"]["Enums"]["banner_link_type"]
          open_in_new_tab?: boolean
          priority?: number
          starts_at?: string | null
          status?: Database["public"]["Enums"]["banner_status"]
          subtitle?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          badge_text?: string | null
          badge_type?: Database["public"]["Enums"]["banner_badge_type"] | null
          created_at?: string
          created_by?: string | null
          ends_at?: string | null
          external_url?: string | null
          id?: string
          image_desktop_url?: string
          image_mobile_url?: string | null
          internal_route?: string | null
          is_sponsored?: boolean
          link_type?: Database["public"]["Enums"]["banner_link_type"]
          open_in_new_tab?: boolean
          priority?: number
          starts_at?: string | null
          status?: Database["public"]["Enums"]["banner_status"]
          subtitle?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: []
      }
      webhook_events: {
        Row: {
          event_type: string | null
          gateway: string
          gateway_event_id: string
          id: string
          invoice_id: string | null
          payload: Json | null
          processed_at: string
        }
        ComputedFields: never
        Insert: {
          event_type?: string | null
          gateway: string
          gateway_event_id: string
          id?: string
          invoice_id?: string | null
          payload?: Json | null
          processed_at?: string
        }
        Update: {
          event_type?: string | null
          gateway?: string
          gateway_event_id?: string
          id?: string
          invoice_id?: string | null
          payload?: Json | null
          processed_at?: string
        }
        Relationships: []
      }
      whatsapp_messages: {
        Row: {
          created_at: string | null
          customer_name: string
          customer_phone: string
          id: string
          message: string
          store_owner_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          customer_name: string
          customer_phone: string
          id?: string
          message: string
          store_owner_id: string
        }
        Update: {
          created_at?: string | null
          customer_name?: string
          customer_phone?: string
          id?: string
          message?: string
          store_owner_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "whatsapp_messages_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "merchant_store_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "whatsapp_messages_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "whatsapp_messages_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "public_profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "whatsapp_messages_store_owner_id_fkey"
            columns: ["store_owner_id"]
            isOneToOne: false
            referencedRelation: "public_store_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      correios_settings_public: {
        Row: {
          is_active: boolean | null
          origin_zipcode: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          is_active?: boolean | null
          origin_zipcode?: string | null
          user_id?: string | null
        }
        Update: {
          is_active?: boolean | null
          origin_zipcode?: string | null
          user_id?: string | null
        }
        Relationships: []
      }
      master_gateway_public_keys: {
        Row: {
          display_name: string | null
          environment: string | null
          gateway_name: string | null
          id: string | null
          is_active: boolean | null
          mercadopago_public_key: string | null
        }
        ComputedFields: never
        Insert: {
          display_name?: string | null
          environment?: string | null
          gateway_name?: string | null
          id?: string | null
          is_active?: boolean | null
          mercadopago_public_key?: string | null
        }
        Update: {
          display_name?: string | null
          environment?: string | null
          gateway_name?: string | null
          id?: string | null
          is_active?: boolean | null
          mercadopago_public_key?: string | null
        }
        Relationships: []
      }
      melhor_envio_settings_public: {
        Row: {
          environment: string | null
          is_active: boolean | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          environment?: string | null
          is_active?: boolean | null
          user_id?: string | null
        }
        Update: {
          environment?: string | null
          is_active?: boolean | null
          user_id?: string | null
        }
        Relationships: []
      }
      merchant_store_payment_settings: {
        Row: {
          boleto_enabled: boolean | null
          boleto_provider: string | null
          credit_card_enabled: boolean | null
          credit_card_installments_no_interest: number | null
          credit_card_provider: string | null
          id: string | null
          infinitepay_client_secret_set: boolean | null
          infinitepay_enabled: boolean | null
          infinitepay_handle: string | null
          infinitepay_webhook_secret_set: boolean | null
          mercadopago_access_token_set: boolean | null
          mercadopago_enabled: boolean | null
          mercadopago_public_key: string | null
          mercadopago_webhook_secret_set: boolean | null
          pagbank_email: string | null
          pagbank_enabled: boolean | null
          pagbank_token_set: boolean | null
          pagbank_webhook_secret_set: boolean | null
          pix_discount_percent: number | null
          pix_enabled: boolean | null
          pix_provider: string | null
          stone_ton_enabled: boolean | null
          stone_ton_merchant_id: string | null
          stone_ton_public_key: string | null
          stone_ton_secret_key_set: boolean | null
          user_id: string | null
          whatsapp_accepts_cash: boolean | null
          whatsapp_accepts_credit: boolean | null
          whatsapp_accepts_debit: boolean | null
          whatsapp_accepts_pix: boolean | null
          whatsapp_accepts_transfer: boolean | null
          whatsapp_enabled: boolean | null
          whatsapp_number: string | null
        }
        ComputedFields: never
        Insert: {
          boleto_enabled?: boolean | null
          boleto_provider?: string | null
          credit_card_enabled?: boolean | null
          credit_card_installments_no_interest?: number | null
          credit_card_provider?: string | null
          id?: string | null
          infinitepay_client_secret_set?: boolean | null
          infinitepay_enabled?: boolean | null
          infinitepay_handle?: string | null
          infinitepay_webhook_secret_set?: boolean | null
          mercadopago_access_token_set?: boolean | null
          mercadopago_enabled?: boolean | null
          mercadopago_public_key?: string | null
          mercadopago_webhook_secret_set?: boolean | null
          pagbank_email?: string | null
          pagbank_enabled?: boolean | null
          pagbank_token_set?: boolean | null
          pagbank_webhook_secret_set?: boolean | null
          pix_discount_percent?: number | null
          pix_enabled?: boolean | null
          pix_provider?: string | null
          stone_ton_enabled?: boolean | null
          stone_ton_merchant_id?: string | null
          stone_ton_public_key?: string | null
          stone_ton_secret_key_set?: boolean | null
          user_id?: string | null
          whatsapp_accepts_cash?: boolean | null
          whatsapp_accepts_credit?: boolean | null
          whatsapp_accepts_debit?: boolean | null
          whatsapp_accepts_pix?: boolean | null
          whatsapp_accepts_transfer?: boolean | null
          whatsapp_enabled?: boolean | null
          whatsapp_number?: string | null
        }
        Update: {
          boleto_enabled?: boolean | null
          boleto_provider?: string | null
          credit_card_enabled?: boolean | null
          credit_card_installments_no_interest?: number | null
          credit_card_provider?: string | null
          id?: string | null
          infinitepay_client_secret_set?: boolean | null
          infinitepay_enabled?: boolean | null
          infinitepay_handle?: string | null
          infinitepay_webhook_secret_set?: boolean | null
          mercadopago_access_token_set?: boolean | null
          mercadopago_enabled?: boolean | null
          mercadopago_public_key?: string | null
          mercadopago_webhook_secret_set?: boolean | null
          pagbank_email?: string | null
          pagbank_enabled?: boolean | null
          pagbank_token_set?: boolean | null
          pagbank_webhook_secret_set?: boolean | null
          pix_discount_percent?: number | null
          pix_enabled?: boolean | null
          pix_provider?: string | null
          stone_ton_enabled?: boolean | null
          stone_ton_merchant_id?: string | null
          stone_ton_public_key?: string | null
          stone_ton_secret_key_set?: boolean | null
          user_id?: string | null
          whatsapp_accepts_cash?: boolean | null
          whatsapp_accepts_credit?: boolean | null
          whatsapp_accepts_debit?: boolean | null
          whatsapp_accepts_pix?: boolean | null
          whatsapp_accepts_transfer?: boolean | null
          whatsapp_enabled?: boolean | null
          whatsapp_number?: string | null
        }
        Relationships: []
      }
      merchant_store_profiles: {
        Row: {
          about_us_text: string | null
          about_us_title: string | null
          address: string | null
          address_city: string | null
          address_complement: string | null
          address_neighborhood: string | null
          address_number: string | null
          address_state: string | null
          address_zip_code: string | null
          banner_desktop_url: string | null
          banner_desktop_urls: Json | null
          banner_mobile_url: string | null
          banner_mobile_urls: Json | null
          banner_rect_1_url: string | null
          banner_rect_2_url: string | null
          button_bg_color: string | null
          button_border_style: string | null
          button_text_color: string | null
          content_banner_enabled: boolean | null
          content_banner_image_url: string | null
          content_banner_subtitle: string | null
          content_banner_subtitle_color: string | null
          content_banner_title: string | null
          content_banner_title_color: string | null
          content_banner_url: string | null
          content_banners: Json | null
          email: string | null
          facebook_url: string | null
          font_family: string | null
          font_weight: number | null
          footer_bg_color: string | null
          footer_text_color: string | null
          header_logo_position: string | null
          home_video_description: string | null
          home_video_enabled: boolean | null
          home_video_id: string | null
          home_video_title: string | null
          home_video_url_original: string | null
          id: string | null
          instagram_url: string | null
          is_maintenance_mode: boolean | null
          main_banner_content: Json | null
          minibanner_1_img2_url: string | null
          minibanner_2_img2_url: string | null
          phone: string | null
          price_color: string | null
          primary_color: string | null
          product_border_style: string | null
          product_button_display: string | null
          product_image_format: string | null
          product_text_alignment: string | null
          return_policy_text: string | null
          secondary_color: string | null
          selected_benefit_banners: Json | null
          source_template_id: string | null
          store_description: string | null
          store_layout: string | null
          store_logo_url: string | null
          store_model: string | null
          store_name: string | null
          store_slug: string | null
          title_color: string | null
          topbar_bg_color: string | null
          topbar_enabled: boolean | null
          topbar_link_target: string | null
          topbar_link_type: string | null
          topbar_text: string | null
          topbar_text_color: string | null
          whatsapp_number: string | null
          x_url: string | null
          youtube_url: string | null
        }
        ComputedFields: never
        Insert: {
          about_us_text?: string | null
          about_us_title?: string | null
          address?: string | null
          address_city?: string | null
          address_complement?: string | null
          address_neighborhood?: string | null
          address_number?: string | null
          address_state?: string | null
          address_zip_code?: string | null
          banner_desktop_url?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_url?: string | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          button_bg_color?: string | null
          button_border_style?: string | null
          button_text_color?: string | null
          content_banner_enabled?: boolean | null
          content_banner_image_url?: string | null
          content_banner_subtitle?: string | null
          content_banner_subtitle_color?: string | null
          content_banner_title?: string | null
          content_banner_title_color?: string | null
          content_banner_url?: string | null
          content_banners?: Json | null
          email?: string | null
          facebook_url?: string | null
          font_family?: string | null
          font_weight?: number | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_title?: string | null
          home_video_url_original?: string | null
          id?: string | null
          instagram_url?: string | null
          is_maintenance_mode?: boolean | null
          main_banner_content?: Json | null
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          phone?: string | null
          price_color?: string | null
          primary_color?: string | null
          product_border_style?: string | null
          product_button_display?: string | null
          product_image_format?: string | null
          product_text_alignment?: string | null
          return_policy_text?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          source_template_id?: string | null
          store_description?: string | null
          store_layout?: string | null
          store_logo_url?: string | null
          store_model?: string | null
          store_name?: string | null
          store_slug?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Update: {
          about_us_text?: string | null
          about_us_title?: string | null
          address?: string | null
          address_city?: string | null
          address_complement?: string | null
          address_neighborhood?: string | null
          address_number?: string | null
          address_state?: string | null
          address_zip_code?: string | null
          banner_desktop_url?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_url?: string | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          button_bg_color?: string | null
          button_border_style?: string | null
          button_text_color?: string | null
          content_banner_enabled?: boolean | null
          content_banner_image_url?: string | null
          content_banner_subtitle?: string | null
          content_banner_subtitle_color?: string | null
          content_banner_title?: string | null
          content_banner_title_color?: string | null
          content_banner_url?: string | null
          content_banners?: Json | null
          email?: string | null
          facebook_url?: string | null
          font_family?: string | null
          font_weight?: number | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_title?: string | null
          home_video_url_original?: string | null
          id?: string | null
          instagram_url?: string | null
          is_maintenance_mode?: boolean | null
          main_banner_content?: Json | null
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          phone?: string | null
          price_color?: string | null
          primary_color?: string | null
          product_border_style?: string | null
          product_button_display?: string | null
          product_image_format?: string | null
          product_text_alignment?: string | null
          return_policy_text?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          source_template_id?: string | null
          store_description?: string | null
          store_layout?: string | null
          store_logo_url?: string | null
          store_model?: string | null
          store_name?: string | null
          store_slug?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "profiles_source_template_id_fkey"
            columns: ["source_template_id"]
            isOneToOne: false
            referencedRelation: "brand_templates"
            referencedColumns: ["id"]
          },
        ]
      }
      merchant_store_subscriptions: {
        Row: {
          billing_cycle: string | null
          created_at: string | null
          current_period_end: string | null
          id: string | null
          no_charge: boolean | null
          payment_method: string | null
          plan_id: string | null
          status: string | null
          updated_at: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          billing_cycle?: string | null
          created_at?: string | null
          current_period_end?: string | null
          id?: string | null
          no_charge?: boolean | null
          payment_method?: string | null
          plan_id?: string | null
          status?: string | null
          updated_at?: string | null
          user_id?: string | null
        }
        Update: {
          billing_cycle?: string | null
          created_at?: string | null
          current_period_end?: string | null
          id?: string | null
          no_charge?: boolean | null
          payment_method?: string | null
          plan_id?: string | null
          status?: string | null
          updated_at?: string | null
          user_id?: string | null
        }
        Relationships: []
      }
      payment_settings_public: {
        Row: {
          boleto_enabled: boolean | null
          boleto_provider: string | null
          created_at: string | null
          credit_card_enabled: boolean | null
          credit_card_installments_no_interest: number | null
          credit_card_provider: string | null
          id: string | null
          infinitepay_enabled: boolean | null
          infinitepay_handle: string | null
          mercadopago_accepts_credit: boolean | null
          mercadopago_accepts_pix: boolean | null
          mercadopago_enabled: boolean | null
          mercadopago_installments_free: number | null
          mercadopago_pix_discount: number | null
          mercadopago_public_key: string | null
          pagbank_accepts_credit: boolean | null
          pagbank_accepts_pix: boolean | null
          pagbank_enabled: boolean | null
          pix_discount_percent: number | null
          pix_enabled: boolean | null
          pix_provider: string | null
          stone_ton_enabled: boolean | null
          updated_at: string | null
          user_id: string | null
          whatsapp_accepts_cash: boolean | null
          whatsapp_accepts_credit: boolean | null
          whatsapp_accepts_debit: boolean | null
          whatsapp_accepts_pix: boolean | null
          whatsapp_accepts_transfer: boolean | null
          whatsapp_enabled: boolean | null
          whatsapp_number: string | null
        }
        ComputedFields: never
        Insert: {
          boleto_enabled?: boolean | null
          boleto_provider?: string | null
          created_at?: string | null
          credit_card_enabled?: boolean | null
          credit_card_installments_no_interest?: number | null
          credit_card_provider?: string | null
          id?: string | null
          infinitepay_enabled?: boolean | null
          infinitepay_handle?: string | null
          mercadopago_accepts_credit?: boolean | null
          mercadopago_accepts_pix?: boolean | null
          mercadopago_enabled?: boolean | null
          mercadopago_installments_free?: number | null
          mercadopago_pix_discount?: number | null
          mercadopago_public_key?: string | null
          pagbank_accepts_credit?: boolean | null
          pagbank_accepts_pix?: boolean | null
          pagbank_enabled?: boolean | null
          pix_discount_percent?: number | null
          pix_enabled?: boolean | null
          pix_provider?: string | null
          stone_ton_enabled?: boolean | null
          updated_at?: string | null
          user_id?: string | null
          whatsapp_accepts_cash?: boolean | null
          whatsapp_accepts_credit?: boolean | null
          whatsapp_accepts_debit?: boolean | null
          whatsapp_accepts_pix?: boolean | null
          whatsapp_accepts_transfer?: boolean | null
          whatsapp_enabled?: boolean | null
          whatsapp_number?: string | null
        }
        Update: {
          boleto_enabled?: boolean | null
          boleto_provider?: string | null
          created_at?: string | null
          credit_card_enabled?: boolean | null
          credit_card_installments_no_interest?: number | null
          credit_card_provider?: string | null
          id?: string | null
          infinitepay_enabled?: boolean | null
          infinitepay_handle?: string | null
          mercadopago_accepts_credit?: boolean | null
          mercadopago_accepts_pix?: boolean | null
          mercadopago_enabled?: boolean | null
          mercadopago_installments_free?: number | null
          mercadopago_pix_discount?: number | null
          mercadopago_public_key?: string | null
          pagbank_accepts_credit?: boolean | null
          pagbank_accepts_pix?: boolean | null
          pagbank_enabled?: boolean | null
          pix_discount_percent?: number | null
          pix_enabled?: boolean | null
          pix_provider?: string | null
          stone_ton_enabled?: boolean | null
          updated_at?: string | null
          user_id?: string | null
          whatsapp_accepts_cash?: boolean | null
          whatsapp_accepts_credit?: boolean | null
          whatsapp_accepts_debit?: boolean | null
          whatsapp_accepts_pix?: boolean | null
          whatsapp_accepts_transfer?: boolean | null
          whatsapp_enabled?: boolean | null
          whatsapp_number?: string | null
        }
        Relationships: []
      }
      public_profiles: {
        Row: {
          created_at: string | null
          display_name: string | null
          id: string | null
          primary_color: string | null
          secondary_color: string | null
          store_description: string | null
          store_logo_url: string | null
          store_name: string | null
          store_slug: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string | null
          display_name?: string | null
          id?: string | null
          primary_color?: string | null
          secondary_color?: string | null
          store_description?: string | null
          store_logo_url?: string | null
          store_name?: string | null
          store_slug?: string | null
        }
        Update: {
          created_at?: string | null
          display_name?: string | null
          id?: string | null
          primary_color?: string | null
          secondary_color?: string | null
          store_description?: string | null
          store_logo_url?: string | null
          store_name?: string | null
          store_slug?: string | null
        }
        Relationships: []
      }
      public_store_products: {
        Row: {
          brand_id: string | null
          category_id: string | null
          created_at: string | null
          description: string | null
          height: number | null
          id: string | null
          image_url: string | null
          images: Json | null
          is_featured: boolean | null
          is_new: boolean | null
          length: number | null
          name: string | null
          popularity_score: number | null
          price: number | null
          promotion_countdown_enabled: boolean | null
          promotion_countdown_ends_at: string | null
          promotion_countdown_text: string | null
          promotional_price: number | null
          sales_count: number | null
          stock: number | null
          store_slug: string | null
          user_id: string | null
          variations: Json | null
          views_count: number | null
          weight: number | null
          width: number | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "products_brand_id_fkey"
            columns: ["brand_id"]
            isOneToOne: false
            referencedRelation: "product_brands"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "products_category_id_fkey"
            columns: ["category_id"]
            isOneToOne: false
            referencedRelation: "product_categories"
            referencedColumns: ["id"]
          },
        ]
      }
      public_store_profiles: {
        Row: {
          about_us_text: string | null
          address: string | null
          address_city: string | null
          address_complement: string | null
          address_neighborhood: string | null
          address_number: string | null
          address_state: string | null
          banner_desktop_url: string | null
          banner_desktop_urls: Json | null
          banner_mobile_url: string | null
          banner_mobile_urls: Json | null
          banner_rect_1_url: string | null
          banner_rect_2_url: string | null
          button_bg_color: string | null
          button_border_style: string | null
          button_text_color: string | null
          checkout_require_address: boolean | null
          checkout_require_cpf: boolean | null
          checkout_require_email: boolean | null
          checkout_require_payment_method: boolean | null
          checkout_require_personal_info: boolean | null
          content_banners: Json | null
          delivery_option: string | null
          display_name: string | null
          facebook_url: string | null
          font_family: string | null
          font_weight: number | null
          footer_bg_color: string | null
          footer_text_color: string | null
          free_shipping_minimum: number | null
          free_shipping_scope: string | null
          header_logo_position: string | null
          home_video_description: string | null
          home_video_enabled: boolean | null
          home_video_id: string | null
          home_video_title: string | null
          id: string | null
          instagram_url: string | null
          is_maintenance_mode: boolean | null
          main_banner_content: Json | null
          merchant_city: string | null
          merchant_reference_cep: string | null
          merchant_state: string | null
          minibanner_1_img2_url: string | null
          minibanner_2_img2_url: string | null
          minimum_order_value: number | null
          pickup_address: string | null
          pickup_hours_saturday_end: string | null
          pickup_hours_saturday_start: string | null
          pickup_hours_weekday_end: string | null
          pickup_hours_weekday_start: string | null
          price_color: string | null
          primary_color: string | null
          product_border_style: string | null
          product_button_display: string | null
          product_image_format: string | null
          product_text_alignment: string | null
          return_policy_text: string | null
          secondary_color: string | null
          selected_benefit_banners: Json | null
          shipping_fixed_fee: number | null
          store_description: string | null
          store_layout: string | null
          store_logo_url: string | null
          store_model: string | null
          store_name: string | null
          store_slug: string | null
          title_color: string | null
          topbar_bg_color: string | null
          topbar_enabled: boolean | null
          topbar_link_target: string | null
          topbar_link_type: string | null
          topbar_text: string | null
          topbar_text_color: string | null
          use_account_address_for_pickup: boolean | null
          whatsapp_number: string | null
          x_url: string | null
          youtube_url: string | null
        }
        ComputedFields: never
        Insert: {
          about_us_text?: string | null
          address?: string | null
          address_city?: string | null
          address_complement?: string | null
          address_neighborhood?: string | null
          address_number?: string | null
          address_state?: string | null
          banner_desktop_url?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_url?: string | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          button_bg_color?: string | null
          button_border_style?: string | null
          button_text_color?: string | null
          checkout_require_address?: boolean | null
          checkout_require_cpf?: boolean | null
          checkout_require_email?: boolean | null
          checkout_require_payment_method?: boolean | null
          checkout_require_personal_info?: boolean | null
          content_banners?: Json | null
          delivery_option?: string | null
          display_name?: string | null
          facebook_url?: string | null
          font_family?: string | null
          font_weight?: number | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          free_shipping_minimum?: number | null
          free_shipping_scope?: string | null
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_title?: string | null
          id?: string | null
          instagram_url?: string | null
          is_maintenance_mode?: boolean | null
          main_banner_content?: Json | null
          merchant_city?: string | null
          merchant_reference_cep?: string | null
          merchant_state?: string | null
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          minimum_order_value?: number | null
          pickup_address?: never
          pickup_hours_saturday_end?: never
          pickup_hours_saturday_start?: never
          pickup_hours_weekday_end?: never
          pickup_hours_weekday_start?: never
          price_color?: string | null
          primary_color?: string | null
          product_border_style?: string | null
          product_button_display?: string | null
          product_image_format?: string | null
          product_text_alignment?: string | null
          return_policy_text?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          shipping_fixed_fee?: number | null
          store_description?: string | null
          store_layout?: string | null
          store_logo_url?: string | null
          store_model?: string | null
          store_name?: string | null
          store_slug?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          use_account_address_for_pickup?: never
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Update: {
          about_us_text?: string | null
          address?: string | null
          address_city?: string | null
          address_complement?: string | null
          address_neighborhood?: string | null
          address_number?: string | null
          address_state?: string | null
          banner_desktop_url?: string | null
          banner_desktop_urls?: Json | null
          banner_mobile_url?: string | null
          banner_mobile_urls?: Json | null
          banner_rect_1_url?: string | null
          banner_rect_2_url?: string | null
          button_bg_color?: string | null
          button_border_style?: string | null
          button_text_color?: string | null
          checkout_require_address?: boolean | null
          checkout_require_cpf?: boolean | null
          checkout_require_email?: boolean | null
          checkout_require_payment_method?: boolean | null
          checkout_require_personal_info?: boolean | null
          content_banners?: Json | null
          delivery_option?: string | null
          display_name?: string | null
          facebook_url?: string | null
          font_family?: string | null
          font_weight?: number | null
          footer_bg_color?: string | null
          footer_text_color?: string | null
          free_shipping_minimum?: number | null
          free_shipping_scope?: string | null
          header_logo_position?: string | null
          home_video_description?: string | null
          home_video_enabled?: boolean | null
          home_video_id?: string | null
          home_video_title?: string | null
          id?: string | null
          instagram_url?: string | null
          is_maintenance_mode?: boolean | null
          main_banner_content?: Json | null
          merchant_city?: string | null
          merchant_reference_cep?: string | null
          merchant_state?: string | null
          minibanner_1_img2_url?: string | null
          minibanner_2_img2_url?: string | null
          minimum_order_value?: number | null
          pickup_address?: never
          pickup_hours_saturday_end?: never
          pickup_hours_saturday_start?: never
          pickup_hours_weekday_end?: never
          pickup_hours_weekday_start?: never
          price_color?: string | null
          primary_color?: string | null
          product_border_style?: string | null
          product_button_display?: string | null
          product_image_format?: string | null
          product_text_alignment?: string | null
          return_policy_text?: string | null
          secondary_color?: string | null
          selected_benefit_banners?: Json | null
          shipping_fixed_fee?: number | null
          store_description?: string | null
          store_layout?: string | null
          store_logo_url?: string | null
          store_model?: string | null
          store_name?: string | null
          store_slug?: string | null
          title_color?: string | null
          topbar_bg_color?: string | null
          topbar_enabled?: boolean | null
          topbar_link_target?: string | null
          topbar_link_type?: string | null
          topbar_text?: string | null
          topbar_text_color?: string | null
          use_account_address_for_pickup?: never
          whatsapp_number?: string | null
          x_url?: string | null
          youtube_url?: string | null
        }
        Relationships: []
      }
    }
    Functions: {
      _active_v2_store_hostname: {
        Args: { p_merchant_id: string }
        Returns: string
      }
      _apply_asaas_financial_event: { Args: { p_event: string }; Returns: Json }
      _asaas_charge_closed: {
        Args: {
          p_last_error_code: string
          p_reservation_state: string
          p_status: string
        }
        Returns: boolean
      }
      _asaas_charge_has_pending_events: {
        Args: { p_charge_id: string }
        Returns: boolean
      }
      _asaas_charge_payload_verdict: {
        Args: { p_charge_id: string; p_payment: Json }
        Returns: string
      }
      _asaas_charge_release_verdict: {
        Args: { p_charge_id: string }
        Returns: string
      }
      _asaas_charge_released: {
        Args: { p_charge_id: string }
        Returns: boolean
      }
      _asaas_charge_stage: {
        Args: {
          p_last_error_code: string
          p_reservation_state: string
          p_status: string
        }
        Returns: string
      }
      _asaas_charge_transition_allowed: {
        Args: { p_new: string; p_old: string }
        Returns: boolean
      }
      _asaas_date: { Args: { p_value: string }; Returns: string }
      _asaas_derive_account_status: {
        Args: {
          p_bank: string
          p_commercial: string
          p_document: string
          p_general: string
        }
        Returns: string
      }
      _asaas_event_status_verdict: {
        Args: { p_kind: string; p_payment: Json }
        Returns: string
      }
      _asaas_financial_event_kind: {
        Args: { p_event_type: string }
        Returns: string
      }
      _asaas_merchant_charge_issue_enabled: {
        Args: { p_store_id: string }
        Returns: boolean
      }
      _asaas_money: { Args: { p_value: string }; Returns: number }
      _asaas_order_binding_charge: {
        Args: { p_order_id: string }
        Returns: boolean
      }
      _asaas_order_gateway_locked: {
        Args: { p_order_id: string }
        Returns: boolean
      }
      _asaas_send_authorizer_allowed: {
        Args: { p_actor: string; p_authorized_by: string; p_store_id: string }
        Returns: boolean
      }
      _assert_asaas_admin_executor: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      _assert_asaas_backend_executor: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      _assert_asaas_financial_executor: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      _assert_catalog_draft_config: {
        Args: { _config: Json; _uid: string }
        Returns: undefined
      }
      _assert_email_campaign_content: {
        Args: {
          p_content: string
          p_cta_label: string
          p_cta_url: string
          p_subject: string
        }
        Returns: undefined
      }
      _bn_activation_detail: {
        Args: {
          p_key_salt: string
          p_store_key: string
          p_template_ids: string[]
        }
        Returns: Json
      }
      _bn_admin_templates: {
        Args: { p_brand_account_id: string; p_template_id: string }
        Returns: string[]
      }
      _bn_list_activations: {
        Args: {
          p_key_salt: string
          p_page: number
          p_page_size: number
          p_plan: string
          p_search: string
          p_status: string
          p_template_ids: string[]
        }
        Returns: Json
      }
      _bn_resolve_caller_account: {
        Args: { p_brand_account_id: string }
        Returns: string
      }
      _bn_store_facts: {
        Args: { p_store_ids: string[] }
        Returns: {
          active_products: number
          minimum_ready: boolean
          progress_percent: number
          store_id: string
        }[]
      }
      _bn_template_filter: {
        Args: { p_account: string; p_template_id: string }
        Returns: string[]
      }
      _bn_valid_activations: {
        Args: { p_template_ids: string[] }
        Returns: {
          activated_at: string
          store_id: string
          template_id: string
        }[]
      }
      _bnr_eligibility: { Args: { p_brand_account_id: string }; Returns: Json }
      _bump_catalog_source: { Args: { _store: string }; Returns: undefined }
      _campaign_has_activity: { Args: { p_id: string }; Returns: boolean }
      _campaign_has_pending: { Args: { p_id: string }; Returns: boolean }
      _campaign_image_display_width: {
        Args: { p_height: number; p_width: number }
        Returns: number
      }
      _campaign_management_flags: { Args: { p_id: string }; Returns: Json }
      _campaign_master_image: {
        Args: { p_alt: string; p_link: string; p_media_id: string }
        Returns: {
          created_at: string
          file_path: string
          file_type: string
          height: number | null
          id: string
          mime_type: string | null
          name: string
          size: number
          updated_at: string
          uploaded_by: string | null
          url: string
          usage_count: number
          width: number | null
        }
        SetofOptions: {
          from: "*"
          to: "media_files"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      _campaign_resolve_audience: {
        Args: { p_filters: Json }
        Returns: {
          email: string
          store_id: string
          store_name: string
        }[]
      }
      _catalog_draft_json: { Args: { _store: string }; Returns: Json }
      _catalog_editorial_allowed: { Args: { _uid: string }; Returns: boolean }
      _catalog_preview_file_allowed: {
        Args: { _operation: string; _path: string }
        Returns: boolean
      }
      _custom_domain_access_state: { Args: { p_store: string }; Returns: Json }
      _custom_domain_norm_or_null: { Args: { p: string }; Returns: string }
      _custom_domain_pilot_matches: {
        Args: { p_normalized_domain: string; p_store: string }
        Returns: boolean
      }
      _custom_domain_provisioning_authz: {
        Args: {
          p_actor: string
          p_merchant_id: string
          p_normalized_domain: string
        }
        Returns: boolean
      }
      _custom_domain_store_eligible: {
        Args: { p_store: string }
        Returns: boolean
      }
      _custom_domain_ui_available: {
        Args: { p_store: string }
        Returns: boolean
      }
      _disconnect_custom_domain: {
        Args: { p_domain_id: string; p_source: string }
        Returns: undefined
      }
      _ecr_escape: { Args: { p: string }; Returns: string }
      _ecr_refresh_campaign_counters: {
        Args: { p_campaign_id: string }
        Returns: undefined
      }
      _finish_asaas_financial_event: {
        Args: {
          p_changed: boolean
          p_charge: string
          p_event: string
          p_outcome: string
          p_status: string
        }
        Returns: Json
      }
      _lock_asaas_charge_order: {
        Args: { p_charge_id: string; p_payment_id: string }
        Returns: undefined
      }
      _lock_asaas_customer_scope: {
        Args: {
          p_account_id: string
          p_actor: string
          p_environment: string
          p_store_id: string
        }
        Returns: undefined
      }
      _managed_store_json: { Args: { p_store_id: string }; Returns: Json }
      _marca_assert_owner_eligible: {
        Args: { p_uid: string }
        Returns: undefined
      }
      _marca_creation_account: { Args: { p_actor: string }; Returns: string }
      _marca_creation_user: { Args: { p_request_id: string }; Returns: string }
      _process_asaas_financial_event: {
        Args: { p_charge: string; p_event: string; p_refunds_complete: boolean }
        Returns: Json
      }
      _settle_asaas_financial_event_by_snapshot: {
        Args: { p_charge: string; p_event: string; p_refunds_complete: boolean }
        Returns: Json
      }
      _subscription_regularization_terms: {
        Args: { p_user_id: string }
        Returns: Json
      }
      activate_marca_scheduled_upgrade: {
        Args: {
          p_payment_id: string
          p_target_subscription_id: string
          p_upgrade_id: string
        }
        Returns: Json
      }
      activate_product_with_plan_validation: {
        Args: { p_active: boolean; p_product_id: string }
        Returns: Json
      }
      activate_template_for_current_user: {
        Args: {
          p_full_name?: string
          p_store_name?: string
          p_template_slug: string
        }
        Returns: Json
      }
      admin_add_email_suppression: {
        Args: { p_email: string; p_reason?: string }
        Returns: string
      }
      admin_ai_image_usage_24h: {
        Args: Record<PropertyKey, never>
        Returns: {
          last_error: string
          last_generation_at: string
          store_id: string
          used_24h: number
        }[]
      }
      admin_archive_email_campaign: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_assign_brand_template: {
        Args: { p_brand_account_id: string; p_template_id: string }
        Returns: undefined
      }
      admin_authorize_asaas_charge_send: {
        Args: {
          p_account_id: string
          p_actor_id: string
          p_attempt_token: string
          p_charge_id: string
          p_environment: string
          p_expires_at: string
          p_external_reference: string
          p_payload_hash: string
          p_store_id: string
        }
        Returns: Json
      }
      admin_authorize_asaas_customer_send: {
        Args: {
          p_account_id: string
          p_actor_id: string
          p_attempt_token: string
          p_customer_id: string
          p_document: string
          p_environment: string
          p_expires_at: string
          p_external_reference: string
          p_payload_hash: string
          p_store_id: string
        }
        Returns: Json
      }
      admin_authorize_asaas_subaccount_creation: {
        Args: { p_actor_id: string; p_expires_at: string; p_store_id: string }
        Returns: Json
      }
      admin_cancel_email_campaign: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_confirm_email_campaign: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_count_campaign_audience: {
        Args: { p_filters: Json }
        Returns: Json
      }
      admin_create_brand_account: {
        Args: { p_display_name: string; p_owner_profile_id?: string }
        Returns: string
      }
      admin_create_contract_draft: {
        Args: {
          p_acceptance_statement: string
          p_content_markdown: string
          p_plan_id: string
          p_requires_reacceptance?: boolean
          p_title: string
          p_version_label: string
        }
        Returns: string
      }
      admin_delete_contract_draft: {
        Args: { p_version_id: string }
        Returns: undefined
      }
      admin_delete_email_campaign: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_disconnect_custom_domain: {
        Args: { p_store_id: string }
        Returns: Json
      }
      admin_end_plan_trial: {
        Args: { p_reason?: string; p_trial_id: string }
        Returns: Json
      }
      admin_get_asaas_baas_overview: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_get_brand_network_activations: {
        Args: {
          p_brand_account_id?: string
          p_page?: number
          p_page_size?: number
          p_plan?: string
          p_search?: string
          p_status?: string
          p_template_id?: string
        }
        Returns: Json
      }
      admin_get_brand_network_metrics: {
        Args: {
          p_brand_account_id?: string
          p_bucket?: string
          p_from: string
          p_template_id?: string
          p_to: string
        }
        Returns: Json
      }
      admin_get_email_campaign: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_get_invoice_indicators: {
        Args: {
          p_limit?: number
          p_month_end?: string
          p_month_start?: string
          p_offset?: number
          p_search?: string
          p_status?: string
        }
        Returns: Json
      }
      admin_grant_plan_trial: {
        Args: { p_reason?: string; p_store_id: string; p_trial_plan: string }
        Returns: Json
      }
      admin_invoice_indicator_status: {
        Args: {
          p_collectible: boolean
          p_due: string
          p_now: string
          p_status: string
        }
        Returns: string
      }
      admin_link_brand_owned_store: {
        Args: { p_brand_account_id: string; p_store_profile_id: string }
        Returns: string
      }
      admin_list_asaas_charge_lifecycle: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_list_asaas_charges: {
        Args: { p_page: number; p_search: string; p_view: string }
        Returns: Json
      }
      admin_list_asaas_order_sync_reviews: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      admin_list_campaign_recipients: {
        Args: {
          p_campaign_id: string
          p_limit?: number
          p_offset?: number
          p_status?: string
        }
        Returns: Json
      }
      admin_list_email_campaigns: {
        Args: {
          p_date_from?: string
          p_date_to?: string
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_status?: string
        }
        Returns: Json
      }
      admin_list_managed_email_campaigns: {
        Args: {
          p_archive?: string
          p_date_from?: string
          p_date_to?: string
          p_limit?: number
          p_offset?: number
          p_search?: string
          p_status?: string
        }
        Returns: Json
      }
      admin_list_subscribers: {
        Args: {
          p_contact?: string
          p_date_from?: string
          p_date_to?: string
          p_limit?: number
          p_offset?: number
          p_plan?: string
          p_products?: string
          p_search?: string
          p_setup?: string
          p_status?: string
        }
        Returns: Json
      }
      admin_log_subscribers_export: {
        Args: { p_count: number; p_filters: Json; p_format: string }
        Returns: undefined
      }
      admin_preview_email_campaign:
        | {
            Args: {
              p_content: string
              p_cta_label: string
              p_cta_url: string
              p_subject: string
            }
            Returns: string
          }
        | {
            Args: {
              p_content: string
              p_cta_label: string
              p_cta_url: string
              p_image_alt: string
              p_image_link_url: string
              p_media_id: string
              p_subject: string
            }
            Returns: string
          }
      admin_publish_contract_version: {
        Args: { p_set_current?: boolean; p_version_id: string }
        Returns: string
      }
      admin_recover_asaas_customer_reservation: {
        Args: {
          p_account_id: string
          p_actor_id: string
          p_attempt_token: string
          p_customer_id: string
          p_document: string
          p_environment: string
          p_external_reference: string
          p_store_id: string
        }
        Returns: Json
      }
      admin_release_asaas_order_charge: {
        Args: { p_actor: string; p_charge_id: string; p_reason: string }
        Returns: Json
      }
      admin_restore_email_campaign: {
        Args: { p_campaign_id: string }
        Returns: Json
      }
      admin_save_email_campaign:
        | {
            Args: {
              p_content: string
              p_cta_label: string
              p_cta_url: string
              p_filters: Json
              p_id: string
              p_name: string
              p_subject: string
            }
            Returns: string
          }
        | {
            Args: {
              p_content: string
              p_cta_label: string
              p_cta_url: string
              p_filters: Json
              p_id: string
              p_image_alt: string
              p_image_link_url: string
              p_media_id: string
              p_name: string
              p_subject: string
            }
            Returns: string
          }
      admin_set_asaas_homologation_ui_access: {
        Args: { p_enabled: boolean; p_notes?: string; p_store_id: string }
        Returns: Json
      }
      admin_set_asaas_merchant_charge_issue: {
        Args: { p_enabled: boolean; p_store_id: string }
        Returns: Json
      }
      admin_set_current_contract_version: {
        Args: { p_version_id: string }
        Returns: undefined
      }
      admin_set_marca_store_membership: {
        Args: { p_active: boolean; p_store_id: string; p_user_id: string }
        Returns: undefined
      }
      admin_set_onboarding_exempt: {
        Args: { p_exempt: boolean; p_store_id: string }
        Returns: Json
      }
      admin_set_store_ai_access: {
        Args: { p_enabled: boolean; p_store_id: string }
        Returns: Json
      }
      admin_set_store_catalog_editorial: {
        Args: { p_enabled: boolean; p_store_id: string }
        Returns: Json
      }
      admin_set_store_custom_domain_pilot: {
        Args: { p_hostname: string; p_store_id: string }
        Returns: Json
      }
      admin_set_store_custom_domains_v2: {
        Args: { p_enabled: boolean; p_store_id: string }
        Returns: Json
      }
      admin_unassign_brand_template: {
        Args: { p_template_id: string }
        Returns: undefined
      }
      admin_unlink_brand_owned_store: {
        Args: { p_brand_account_id: string; p_store_profile_id: string }
        Returns: boolean
      }
      admin_update_contract_draft: {
        Args: {
          p_acceptance_statement: string
          p_content_markdown: string
          p_requires_reacceptance: boolean
          p_title: string
          p_version_id: string
        }
        Returns: undefined
      }
      apply_asaas_account_webhook: {
        Args: {
          p_account_id: string
          p_bank_account_status: string
          p_commercial_status: string
          p_document_status: string
          p_event_id: string
          p_event_type: string
          p_general_approval_status: string
          p_payload: Json
          p_store_id: string
          p_webhook_token_hash: string
        }
        Returns: Json
      }
      apply_asaas_charge_provider_snapshot: {
        Args: {
          p_expected_revision: number
          p_payment_id: string
          p_snapshot: Json
          p_store_id: string
        }
        Returns: Json
      }
      apply_checkout_payment_result: {
        Args: { p_order_id: string }
        Returns: Json
      }
      apply_confirmed_plan_downgrade: {
        Args: { p_new_plan: string; p_store_id: string }
        Returns: number
      }
      apply_custom_domain_verification: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_expected_access: Json
          p_expected_config: Json
          p_expected_updated_at: string
          p_pilot_hostname: string
          p_result: Json
          p_state: string
        }
        Returns: Json
      }
      apply_lapsed_secondary_plan_limit: {
        Args: { p_store_id: string }
        Returns: Json
      }
      apply_master_subscription_webhook: {
        Args: {
          p_claim_token: string
          p_event_key: string
          p_kind: string
          p_resource: Json
        }
        Returns: Json
      }
      apply_nonpayment_downgrade: {
        Args: { p_subscription_id: string }
        Returns: Json
      }
      apply_template_to_existing_store: {
        Args: { p_force?: boolean; p_template_id: string; p_user_id: string }
        Returns: Json
      }
      apply_template_to_existing_store_impl: {
        Args: { p_force?: boolean; p_template_id: string; p_user_id: string }
        Returns: Json
      }
      assert_caller_is_admin: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      authorize_checkout_payment: {
        Args: {
          p_method: string
          p_order_id: string
          p_token_hash: string
          p_user_id: string
        }
        Returns: Json
      }
      authorize_checkout_payment_status: {
        Args: {
          p_method: string
          p_order_id: string
          p_token_hash: string
          p_user_id: string
        }
        Returns: Json
      }
      authorize_onboarding_identity_application: {
        Args: {
          p_context_hash?: string
          p_layout_id: string
          p_palette_id: string
          p_store_id: string
        }
        Returns: Json
      }
      backfill_partner_templates: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      backfill_partner_templates_impl: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      backfill_store_customers: {
        Args: { p_dry_run?: boolean; p_limit?: number; p_store_id: string }
        Returns: Json
      }
      backfill_store_onboarding_states: {
        Args: { p_limit?: number }
        Returns: Json
      }
      begin_asaas_charge_operation: {
        Args: {
          p_account_id: string
          p_actor: string
          p_environment: string
          p_kind: string
          p_order_id: string
          p_store_id: string
        }
        Returns: Json
      }
      begin_asaas_charge_reconciliation: {
        Args: { p_payment_id: string; p_store_id: string }
        Returns: Json
      }
      begin_asaas_subaccount_creation:
        | {
            Args: {
              p_actor: string
              p_store_id: string
              p_webhook_token_hash: string
            }
            Returns: Json
          }
        | {
            Args: {
              p_actor: string
              p_authorization_id: string
              p_store_id: string
              p_webhook_token_hash: string
            }
            Returns: Json
          }
      begin_checkout_attempt: {
        Args: { p_customer_id?: string; p_store_owner_id: string }
        Returns: Json
      }
      begin_custom_domain_provisioning: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_expected_updated_at: string
        }
        Returns: Json
      }
      begin_editorial_catalog_publication: {
        Args: { _expected_updated_at: string; _idempotency_key: string }
        Returns: Json
      }
      begin_marca_second_store_creation: {
        Args: {
          p_actor: string
          p_email: string
          p_key: string
          p_owner_name: string
          p_store_name: string
        }
        Returns: Json
      }
      begin_my_catalog_preview: {
        Args: { _expected_revision: number }
        Returns: Json
      }
      begin_subscription_regularization: {
        Args: { p_user_id: string }
        Returns: Json
      }
      bind_marca_upgrade_target: {
        Args: { p_subscription_id: string; p_upgrade_id: string }
        Returns: boolean
      }
      brand_template_has_history: {
        Args: { p_template_id: string }
        Returns: boolean
      }
      campaign_master_asset_mutable: {
        Args: { p_path: string }
        Returns: boolean
      }
      can_actor_manage_marca_store: {
        Args: { p_actor: string; p_store_id: string }
        Returns: boolean
      }
      can_manage_owned_store: { Args: { p_store_id: string }; Returns: boolean }
      cancel_account_deletion_request: {
        Args: { p_request_id: string }
        Returns: Json
      }
      capture_asaas_subaccount_credentials: {
        Args: {
          p_account_number: string
          p_api_key_fingerprint: string
          p_asaas_account_id: string
          p_attempt_token: string
          p_encrypted_api_key: string
          p_wallet_id: string
        }
        Returns: boolean
      }
      check_email_unsubscribe_token: {
        Args: { p_token: string }
        Returns: string
      }
      check_media_file_usage: { Args: { file_id: string }; Returns: boolean }
      check_order_rate_limit: { Args: { client_ip: string }; Returns: boolean }
      claim_asaas_charge_send: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_authorization_id: string
          p_charge_id: string
          p_environment: string
          p_external_reference: string
          p_payload_hash: string
          p_store_id: string
        }
        Returns: Json
      }
      claim_asaas_customer_send: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_authorization_id: string
          p_customer_id: string
          p_document: string
          p_environment: string
          p_external_reference: string
          p_payload_hash: string
          p_store_id: string
        }
        Returns: Json
      }
      claim_brand_network_report_send: {
        Args: { p_queue_id: string }
        Returns: Json
      }
      claim_checkout_payment: {
        Args: {
          p_gateway: string
          p_method: string
          p_order_id: string
          p_status_only?: boolean
          p_token_hash: string
          p_user_id: string
        }
        Returns: Json
      }
      claim_custom_domain: { Args: { p_domain: string }; Returns: Json }
      claim_email_queue_batch: {
        Args: {
          p_limit?: number
          p_lock_timeout_minutes?: number
          p_worker?: string
        }
        Returns: {
          attempts: number
          category: string
          created_at: string
          html: string | null
          id: string
          idempotency_key: string | null
          last_error: string | null
          locked_at: string | null
          locked_by: string | null
          payload: Json | null
          priority: number
          provider_message_id: string | null
          scheduled_at: string | null
          send_started_at: string | null
          sent_at: string | null
          status: string
          store_name: string | null
          subject: string
          template: string | null
          template_id: string | null
          template_name: string | null
          tenant_id: string | null
          to_email: string
        }[]
        SetofOptions: {
          from: "*"
          to: "email_queue"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      claim_marca_recurrence_cancellation: {
        Args: { p_actor: string; p_store_id: string; p_subscription_id: string }
        Returns: Json
      }
      claim_marca_upgrade_checkout: {
        Args: { p_user_id: string }
        Returns: Json
      }
      claim_master_subscription_webhook: {
        Args: { p_event_key: string; p_resource_id: string; p_topic: string }
        Returns: Json
      }
      claim_order_legacy_gateway_issue: {
        Args: {
          p_gateway: string
          p_order_id: string
          p_token_hash: string
          p_user_id: string
        }
        Returns: Json
      }
      clone_product_variants: {
        Args: { p_source_product_id: string; p_target_product_id: string }
        Returns: number
      }
      clone_template_to_store: {
        Args: { p_template_id: string; p_user_id: string }
        Returns: Json
      }
      clone_template_to_store_guarded: {
        Args: { p_template_id: string; p_user_id: string }
        Returns: Json
      }
      close_checkout_attempt: {
        Args: { p_attempt_id: string; p_guest_payment_token: string }
        Returns: undefined
      }
      complement_template_data: {
        Args: { p_template_id: string; p_user_id: string }
        Returns: Json
      }
      complement_template_data_impl: {
        Args: { p_template_id: string; p_user_id: string }
        Returns: Json
      }
      complete_asaas_charge_send: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_charge_id: string
          p_environment: string
          p_external_reference: string
          p_match_count: number
          p_payment: Json
          p_store_id: string
        }
        Returns: Json
      }
      complete_asaas_customer_reservation: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_customer_id: string
          p_document: string
          p_environment: string
          p_external_reference: string
          p_match_count: number
          p_provider_id: string
          p_store_id: string
        }
        Returns: Json
      }
      complete_asaas_subaccount_creation: {
        Args: {
          p_attempt_token: string
          p_bank_account_status: string
          p_commercial_status: string
          p_document_status: string
          p_general_approval_status: string
          p_last_error_code: string
          p_status: string
        }
        Returns: boolean
      }
      complete_custom_domain_provisioning: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_error: string
          p_expected_updated_at: string
          p_external_hostname_id: string
          p_observation?: Json
          p_routing_status: string
          p_ssl_status: string
          p_state: string
        }
        Returns: Json
      }
      complete_marca_recurrence_cancellation: {
        Args: {
          p_after: string
          p_before: string
          p_subscription_id: string
          p_token: string
        }
        Returns: Json
      }
      complete_marca_second_store_creation: {
        Args: {
          p_attempt_token: string
          p_request_id: string
          p_user_id: string
        }
        Returns: Json
      }
      complete_my_catalog_preview: {
        Args: {
          _page_count: number
          _preview_id: string
          _publication_baseline: Json
        }
        Returns: Json
      }
      compute_brand_network_metrics: {
        Args: {
          p_bucket?: string
          p_from: string
          p_template_ids: string[]
          p_to: string
        }
        Returns: Json
      }
      compute_store_completion_snapshot: {
        Args: { p_store_id: string }
        Returns: Json
      }
      confirm_email_unsubscribe: { Args: { p_token: string }; Returns: string }
      convert_quote_to_order: {
        Args: {
          p_payment_method: string
          p_quote_id: string
          p_use_current_prices?: boolean
        }
        Returns: Json
      }
      copy_template_products_to_store: {
        Args: { p_template_id: string; p_user_id: string }
        Returns: number
      }
      coupon_usage_is_valid: {
        Args: { p_email: string; p_order_id: string }
        Returns: boolean
      }
      create_checkout_order: {
        Args: {
          p_checkout_origin?: string
          p_customer_address?: string
          p_customer_email?: string
          p_customer_id?: string
          p_customer_name?: string
          p_customer_phone?: string
          p_delivery_fee?: number
          p_delivery_method?: string
          p_is_guest_order?: boolean
          p_items?: Json
          p_notes?: string
          p_order_source?: string
          p_payment_method?: string
          p_payment_status?: string
          p_status?: string
          p_store_owner_id: string
          p_subtotal?: number
          p_total_amount?: number
        }
        Returns: Json
      }
      create_checkout_order_once: {
        Args: {
          p_attempt_id: string
          p_guest_payment_token: string
          p_order: Json
        }
        Returns: Json
      }
      create_email_unsubscribe_token: {
        Args: { p_email: string; p_ttl_days?: number }
        Returns: string
      }
      create_manual_store_customer: {
        Args: {
          p_cpf?: string
          p_email: string
          p_full_name: string
          p_phone?: string
        }
        Returns: string
      }
      create_public_landing_ticket: {
        Args: {
          p_categoria: string
          p_cpf_cnpj?: string
          p_email: string
          p_empresa?: string
          p_loja_url_ou_nome?: string
          p_mensagem: string
          p_nome: string
          p_tipo_problema?: string
        }
        Returns: Json
      }
      create_store_referral: {
        Args: {
          p_inviter_store_id: string
          p_new_store_id: string
          p_template_id?: string
        }
        Returns: boolean
      }
      discard_my_catalog_preview: {
        Args: { _preview_id: string }
        Returns: undefined
      }
      disconnect_custom_domain: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      enqueue_brand_network_report: {
        Args: { p_html: string; p_max_attempts?: number; p_run_id: string }
        Returns: Json
      }
      enqueue_marketing_email: {
        Args: {
          p_html: string
          p_idempotency_key: string
          p_payload?: Json
          p_priority?: number
          p_subject: string
          p_tenant_id?: string
          p_to_email: string
        }
        Returns: Json
      }
      ensure_catalog_share_code: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      expire_abandoned_checkout_attempts: {
        Args: { p_limit?: number }
        Returns: number
      }
      expire_plan_trials: { Args: Record<PropertyKey, never>; Returns: Json }
      expire_stale_pix_payments: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      expire_subscription_regularization: {
        Args: { p_gateway_status: string; p_regularization_id: string }
        Returns: Json
      }
      fail_asaas_subaccount_creation: {
        Args: {
          p_account_number: string
          p_asaas_account_id: string
          p_attempt_token: string
          p_error_code: string
          p_wallet_id: string
        }
        Returns: boolean
      }
      fail_custom_domain_provisioning: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_error: string
          p_expected_updated_at: string
          p_next_retry_at: string
        }
        Returns: Json
      }
      fail_marca_recurrence_cancellation: {
        Args: { p_subscription_id: string; p_token: string }
        Returns: undefined
      }
      fail_marca_second_store_creation: {
        Args: { p_attempt_token: string; p_code: string; p_request_id: string }
        Returns: boolean
      }
      finalize_custom_domain_revoke: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_expected_updated_at: string
        }
        Returns: Json
      }
      force_sync_brand_template: {
        Args: { p_template_id: string }
        Returns: Json
      }
      generate_brand_network_monthly_report: {
        Args: { p_brand_account_id: string; p_period_start: string }
        Returns: Json
      }
      generate_catalog_share_code: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      generate_customer_code: { Args: { merchant_id: string }; Returns: string }
      generate_order_number: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      generate_quote_number: {
        Args: { p_store_owner_id: string }
        Returns: string
      }
      generate_store_slug: { Args: { p_store_name: string }; Returns: string }
      generate_template_slug: {
        Args: { template_name: string }
        Returns: string
      }
      generate_ticket_number: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      get_active_banners_count: {
        Args: Record<PropertyKey, never>
        Returns: {
          sponsored_active: number
          total_active: number
        }[]
      }
      get_asaas_charge_reservation: {
        Args: {
          p_account_id: string
          p_actor: string
          p_environment: string
          p_order_id: string
          p_store_id: string
        }
        Returns: Json
      }
      get_banner_metrics: {
        Args: { p_banner_id: string; p_days?: number }
        Returns: {
          clicks: number
          ctr: number
          impressions: number
        }[]
      }
      get_base_store_plan: { Args: { p_store_id: string }; Returns: string }
      get_brand_inherited_plan: {
        Args: { p_store_id: string }
        Returns: string
      }
      get_brand_owned_stores: {
        Args: { p_brand_account_id: string }
        Returns: {
          created_at: string
          link_origin: string
          slot: number
          store_name: string
          store_profile_id: string
          store_role: string
          store_slug: string
        }[]
      }
      get_current_marca_contract: {
        Args: { p_brand_account_id?: string }
        Returns: Json
      }
      get_effective_store_plan: { Args: { p_store_id: string }; Returns: Json }
      get_master_gateway_public_config: {
        Args: Record<PropertyKey, never>
        Returns: {
          display_name: string
          environment: string
          gateway_name: string
          mercadopago_public_key: string
        }[]
      }
      get_melhor_envio_status: {
        Args: { p_user_id: string }
        Returns: {
          environment: string
          is_active: boolean
          user_id: string
        }[]
      }
      get_my_asaas_homologation_ui_access: {
        Args: { p_store_id?: string }
        Returns: Json
      }
      get_my_asaas_order_charge: { Args: { p_order_id: string }; Returns: Json }
      get_my_asaas_receivables: {
        Args: {
          p_from: string
          p_page: number
          p_search: string
          p_status: string
          p_to: string
        }
        Returns: Json
      }
      get_my_asaas_receivables_access: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      get_my_brand_network_activation_detail: {
        Args: { p_brand_account_id?: string; p_store_key: string }
        Returns: Json
      }
      get_my_brand_network_activations: {
        Args: {
          p_brand_account_id?: string
          p_page?: number
          p_page_size?: number
          p_plan?: string
          p_search?: string
          p_status?: string
          p_template_id?: string
        }
        Returns: Json
      }
      get_my_brand_network_dashboard: {
        Args: {
          p_brand_account_id?: string
          p_bucket?: string
          p_from: string
          p_template_id?: string
          p_to: string
        }
        Returns: Json
      }
      get_my_catalog_draft: { Args: Record<PropertyKey, never>; Returns: Json }
      get_my_catalog_editorial_access: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      get_my_current_catalog_state: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_custom_domain_v2: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_managed_marca_stores: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_marca_offer: { Args: Record<PropertyKey, never>; Returns: Json }
      get_my_marca_store_slots: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_marca_upgrade: { Args: Record<PropertyKey, never>; Returns: Json }
      get_my_marca_upgrade_checkout: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_selected_store_domain: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_my_store_context: { Args: { p_store_id?: string }; Returns: Json }
      get_my_subscription_regularization: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      get_product_plan_usage: { Args: { p_store_id: string }; Returns: Json }
      get_public_quote_by_token: { Args: { p_token: string }; Returns: Json }
      get_referral_stats: {
        Args: { p_store_id: string }
        Returns: {
          active_referrals: number
          total_referrals: number
        }[]
      }
      get_store_customer_limit: {
        Args: { p_store_id: string }
        Returns: number
      }
      get_store_plan_context: { Args: { p_store_id: string }; Returns: Json }
      get_template_by_slug: {
        Args: { p_slug: string }
        Returns: {
          id: string
          is_link_active: boolean
          logo_url: string
          name: string
          status: Database["public"]["Enums"]["brand_template_status"]
        }[]
      }
      get_variant_limits: { Args: Record<PropertyKey, never>; Returns: Json }
      has_role: {
        Args: {
          _role: Database["public"]["Enums"]["app_role"]
          _user_id: string
        }
        Returns: boolean
      }
      increment_email_metric_counters: {
        Args: { p_tenant_id: string }
        Returns: undefined
      }
      increment_template_link_clicks: {
        Args: { p_template_slug: string }
        Returns: boolean
      }
      insert_order_items_secure: {
        Args: { p_items: Json; p_order_id: string }
        Returns: undefined
      }
      is_active_store: { Args: { store_id: string }; Returns: boolean }
      is_email_suppressed: { Args: { p_email: string }; Returns: boolean }
      is_legacy_stock_order: { Args: { p_order_id: string }; Returns: boolean }
      is_plan_contract_ready: { Args: { p_plan_id: string }; Returns: boolean }
      is_plan_marca_enabled: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      is_public_product_of_store: {
        Args: { _product_id: string; _store_id: string }
        Returns: boolean
      }
      is_public_store: { Args: { store_user_id: string }; Returns: boolean }
      is_public_store_active: { Args: { _store_id: string }; Returns: boolean }
      is_quote_owner: { Args: { p_quote_id: string }; Returns: boolean }
      is_quote_publicly_accessible: {
        Args: { p_quote_id: string }
        Returns: boolean
      }
      is_reserved_custom_domain: {
        Args: { p_domain: string }
        Returns: boolean
      }
      link_template_to_profile: {
        Args: { p_profile_id: string; p_template_id: string }
        Returns: boolean
      }
      link_template_to_profile_impl: {
        Args: { p_profile_id: string; p_template_id: string }
        Returns: boolean
      }
      list_asaas_financial_recovery_stores: {
        Args: { p_limit: number }
        Returns: Json
      }
      log_audit_event: {
        Args: {
          p_action: string
          p_entity_id?: string
          p_entity_type: string
          p_ip_address?: string
          p_metadata?: Json
        }
        Returns: string
      }
      marca_activation_block_reason: {
        Args: { p_subscription_id: string }
        Returns: string
      }
      mark_brand_network_report_delivery_unknown: {
        Args: { p_queue_id: string; p_reason: string }
        Returns: undefined
      }
      mark_brand_network_report_queued: {
        Args: { p_email_queue_id: string; p_run_id: string }
        Returns: undefined
      }
      mark_custom_domain_removal_pending: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_expected_updated_at: string
          p_reason: string
        }
        Returns: Json
      }
      mark_marca_recurrence_cancellation_sent: {
        Args: { p_subscription_id: string; p_token: string }
        Returns: undefined
      }
      merchant_associate_asaas_order_payer: {
        Args: {
          p_account_id: string
          p_actor: string
          p_customer_id: string
          p_environment: string
          p_order_id: string
          p_store_id: string
        }
        Returns: Json
      }
      merchant_authorize_asaas_charge_send: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_charge_id: string
          p_environment: string
          p_expires_at: string
          p_external_reference: string
          p_payload_hash: string
          p_store_id: string
        }
        Returns: Json
      }
      merchant_authorize_asaas_customer_send: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_customer_id: string
          p_document: string
          p_environment: string
          p_expires_at: string
          p_external_reference: string
          p_payload_hash: string
          p_store_id: string
        }
        Returns: Json
      }
      merchant_reply_support_ticket: {
        Args: { _message: string; _ticket_id: string }
        Returns: string
      }
      merchant_request_store_id: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      merchant_save_customer_primary_address: {
        Args: {
          p_cep: string
          p_city: string
          p_complement: string
          p_customer_id: string
          p_neighborhood: string
          p_number: string
          p_recipient_name: string
          p_state: string
          p_street: string
        }
        Returns: Json
      }
      normalize_custom_domain: { Args: { p_input: string }; Returns: string }
      normalize_custom_domain_hostname: {
        Args: { p_hostname: string }
        Returns: string
      }
      normalize_email: { Args: { p_email: string }; Returns: string }
      normalize_search_text: { Args: { input_text: string }; Returns: string }
      order_items_unchanged: {
        Args: { p_items: Json; p_order_id: string }
        Returns: boolean
      }
      plan_rank: { Args: { _plan: string }; Returns: number }
      prepare_asaas_homologation_order: {
        Args: {
          p_account_id: string
          p_actor: string
          p_customer_id: string
          p_environment: string
          p_store_id: string
          p_total: number
        }
        Returns: Json
      }
      prepare_my_marca_brand_account: {
        Args: { p_display_name?: string }
        Returns: Json
      }
      process_asaas_financial_webhook_event: {
        Args: { p_event_row_id: string; p_store_id: string }
        Returns: Json
      }
      process_marca_scheduled_upgrades: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      propagate_brand_plan_to_secondaries: {
        Args: { p_owner_id: string }
        Returns: number
      }
      propagate_content_banner_from_template: {
        Args: { p_user_id: string }
        Returns: Json
      }
      publish_editorial_catalog: {
        Args: { _publication_id: string }
        Returns: Json
      }
      reactivate_products_after_upgrade: {
        Args: { p_max_products: number; p_user_id: string }
        Returns: number
      }
      reapply_plan_limits_after_trial: {
        Args: { p_plan: string; p_store_id: string }
        Returns: number
      }
      recompute_product_popularity: {
        Args: { p_user_id: string }
        Returns: undefined
      }
      recompute_product_variant_stock: {
        Args: { p_product_id: string }
        Returns: undefined
      }
      recompute_store_onboarding_state: {
        Args: { p_store_id: string }
        Returns: Json
      }
      reconcile_asaas_account_events: {
        Args: {
          p_account_id: string
          p_bank_account_status: string
          p_commercial_status: string
          p_document_status: string
          p_expected_revision: number
          p_general_approval_status: string
          p_store_id: string
          p_through: string
          p_webhook_token_hash: string
        }
        Returns: Json
      }
      record_asaas_charge_bank_slip: {
        Args: {
          p_account_id: string
          p_actor: string
          p_bank_slip_url: string
          p_bar_code: string
          p_charge_id: string
          p_environment: string
          p_identification_field: string
          p_invoice_url: string
          p_payment_id: string
          p_store_id: string
        }
        Returns: Json
      }
      record_asaas_charge_operation_result: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_environment: string
          p_http_status: number
          p_operation_id: string
          p_payer_action_url: string
          p_result: string
          p_store_id: string
        }
        Returns: Json
      }
      record_asaas_charge_rejected: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_charge_id: string
          p_environment: string
          p_http_status: number
          p_store_id: string
        }
        Returns: Json
      }
      record_asaas_charge_unknown: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_charge_id: string
          p_environment: string
          p_store_id: string
        }
        Returns: Json
      }
      record_asaas_customer_unknown: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_customer_id: string
          p_environment: string
          p_store_id: string
        }
        Returns: boolean
      }
      record_asaas_financial_webhook_event: {
        Args: {
          p_account_id: string
          p_event_created_at: string
          p_event_id: string
          p_event_type: string
          p_payload: Json
          p_payload_hash: string
          p_payment_id: string
          p_store_id: string
          p_webhook_token_hash: string
        }
        Returns: Json
      }
      record_brand_network_report_provider_id: {
        Args: { p_provider_id: string; p_queue_id: string }
        Returns: undefined
      }
      record_checkout_payment_result: {
        Args: {
          p_external_id?: string
          p_order_id: string
          p_pix_expires_at?: string
          p_qr?: string
          p_qr_base64?: string
          p_state: string
        }
        Returns: undefined
      }
      record_plan_contract_acceptance: {
        Args: {
          p_billing_cycle: string
          p_brand_account_id: string
          p_ip_address?: string
          p_plan_id: string
          p_request_id?: string
          p_user_agent?: string
          p_user_id: string
        }
        Returns: Json
      }
      record_subscription_regularization_charge: {
        Args: { p_regularization_id: string; p_resource: Json }
        Returns: Json
      }
      recover_asaas_charge_reservation: {
        Args: {
          p_account_id: string
          p_actor: string
          p_attempt_token: string
          p_charge_id: string
          p_environment: string
          p_store_id: string
        }
        Returns: Json
      }
      recover_asaas_financial_webhook_events: {
        Args: {
          p_ignore_schedule: boolean
          p_include_held: boolean
          p_limit: number
          p_store_id: string
        }
        Returns: Json
      }
      regenerate_custom_domain_challenge: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      release_master_subscription_webhook: {
        Args: { p_claim_token: string; p_event_key: string }
        Returns: undefined
      }
      release_subscription_regularization_charge: {
        Args: { p_regularization_id: string }
        Returns: undefined
      }
      render_email_campaign_html:
        | {
            Args: {
              p_content: string
              p_cta_label: string
              p_cta_url: string
              p_subject: string
              p_unsubscribe_url: string
            }
            Returns: string
          }
        | {
            Args: {
              p_content: string
              p_cta_label: string
              p_cta_url: string
              p_image_alt: string
              p_image_link_url: string
              p_media_id: string
              p_subject: string
              p_unsubscribe_url: string
            }
            Returns: string
          }
      reorder_product_images: {
        Args: { p_ids: string[]; p_product_id: string }
        Returns: undefined
      }
      repair_incomplete_template_stores: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      replace_manual_order_items: {
        Args: { p_items: Json; p_order_id: string }
        Returns: undefined
      }
      reserve_asaas_charge: {
        Args: {
          p_account_id: string
          p_actor: string
          p_customer_id: string
          p_due_date: string
          p_environment: string
          p_order_id: string
          p_store_id: string
        }
        Returns: Json
      }
      reserve_asaas_customer: {
        Args: {
          p_account_id: string
          p_actor: string
          p_customer_profile_id?: string
          p_document: string
          p_email?: string
          p_environment: string
          p_name: string
          p_phone?: string
          p_store_id: string
        }
        Returns: Json
      }
      reserve_order_item_stock: {
        Args: {
          p_order_id: string
          p_product_id: string
          p_qty: number
          p_store_owner_id: string
          p_variant_id: string
        }
        Returns: Record<string, unknown>
      }
      reserve_order_item_variant: {
        Args: {
          p_order_id: string
          p_product_id: string
          p_qty: number
          p_store_owner_id: string
          p_variant_id: string
        }
        Returns: Record<string, unknown>
      }
      resolve_asaas_financial_webhook_scope: {
        Args: { p_store_id: string; p_webhook_token_hash: string }
        Returns: Json
      }
      resolve_campaign_marketing_email: {
        Args: { p_account: string; p_commercial: string }
        Returns: string
      }
      resolve_catalog_share_code: {
        Args: { _code: string }
        Returns: {
          catalog_updated_at: string
          catalog_url: string
          store_name: string
          store_slug: string
        }[]
      }
      resolve_public_store_by_domain: {
        Args: { p_hostname: string }
        Returns: {
          store_id: string
          store_slug: string
        }[]
      }
      resolve_store_preferred_hostname: {
        Args: { p_store_slug: string }
        Returns: string
      }
      restore_order_variant_stock: {
        Args: { p_order_id: string; p_reason: string }
        Returns: number
      }
      revoke_custom_domain_internal: {
        Args: {
          p_actor: string
          p_domain_id: string
          p_expected_updated_at: string
        }
        Returns: Json
      }
      save_my_catalog_draft: {
        Args: {
          _config: Json
          _expected_revision: number
          _schema_version: number
        }
        Returns: Json
      }
      save_product_variant_matrix: {
        Args: {
          p_enabled: boolean
          p_groups?: Json
          p_product_id: string
          p_simple_stock?: number
          p_variants?: Json
        }
        Returns: Json
      }
      schedule_my_marca_upgrade: {
        Args: { p_contract_acceptance_id: string; p_target_cycle: string }
        Returns: Json
      }
      search_store_products: {
        Args: {
          p_category_id?: string
          p_limit?: number
          p_offset?: number
          p_query: string
          p_store_slug: string
        }
        Returns: {
          brand_id: string
          category_id: string
          height: number
          id: string
          image_url: string
          images: Json
          is_featured: boolean
          is_new: boolean
          length: number
          name: string
          popularity_score: number
          price: number
          promotion_countdown_enabled: boolean
          promotion_countdown_ends_at: string
          promotion_countdown_text: string
          promotional_price: number
          relevance: number
          stock: number
          total_count: number
          variations: Json
          weight: number
          width: number
        }[]
      }
      set_current_catalog: {
        Args: { _path: string; _url: string }
        Returns: undefined
      }
      set_onboarding_business_context: {
        Args: { p_business_context: string; p_store_id: string }
        Returns: undefined
      }
      settle_asaas_charge_operation: {
        Args: {
          p_account_id: string
          p_actor: string
          p_environment: string
          p_official: Json
          p_operation_id: string
          p_store_id: string
        }
        Returns: Json
      }
      show_limit: { Args: Record<PropertyKey, never>; Returns: number }
      show_trgm: { Args: { "": string }; Returns: string[] }
      support_reply_merchant_ticket: {
        Args: { _message: string; _ticket_id: string }
        Returns: string
      }
      sync_brand_network_report_status: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      sync_customer_from_order: { Args: { p_order_id: string }; Returns: Json }
      sync_invoice_for_payment: {
        Args: { p_payment_id: string }
        Returns: string
      }
      sync_template_from_profile: {
        Args: { p_template_id: string }
        Returns: undefined
      }
      sync_template_from_profile_guarded: {
        Args: { p_template_id: string }
        Returns: undefined
      }
      template_integrity_check: { Args: { p_user_id: string }; Returns: Json }
      track_template_click: {
        Args: {
          p_ip_address?: string
          p_session_id?: string
          p_template_slug: string
          p_user_agent?: string
        }
        Returns: boolean
      }
      unaccent: { Args: { "": string }; Returns: string }
      update_manual_order: {
        Args: { p_items: Json; p_order: Json; p_order_id: string }
        Returns: undefined
      }
      validate_marca_checkout: {
        Args: {
          p_acceptance_id: string
          p_billing_cycle: string
          p_brand_account_id: string
          p_user_id: string
        }
        Returns: Json
      }
      validate_store_coupon: {
        Args: { p_code: string; p_store_user_id: string }
        Returns: {
          code: string
          discount_type: string
          discount_value: number
          id: string
          min_order_value: number
          single_use: boolean
          user_id: string
        }[]
      }
      verify_internal_job_token: {
        Args: { p_job: string; p_token: string }
        Returns: boolean
      }
    }
    Enums: {
      app_role: "admin" | "user" | "financeiro" | "suporte" | "tecnico"
      banner_badge_type:
        | "default"
        | "info"
        | "success"
        | "warning"
        | "sponsored"
      banner_event_type: "impression" | "click"
      banner_link_type: "internal" | "external"
      banner_status: "draft" | "active" | "paused" | "archived"
      brand_template_status: "draft" | "active" | "inactive"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      app_role: ["admin", "user", "financeiro", "suporte", "tecnico"],
      banner_badge_type: ["default", "info", "success", "warning", "sponsored"],
      banner_event_type: ["impression", "click"],
      banner_link_type: ["internal", "external"],
      banner_status: ["draft", "active", "paused", "archived"],
      brand_template_status: ["draft", "active", "inactive"],
    },
  },
} as const
