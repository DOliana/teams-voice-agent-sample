using System.Collections.Frozen;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace TicketApi;

public sealed partial class TicketLookup(ILogger<TicketLookup> logger)
{
    private static readonly FrozenDictionary<string, TicketStatus> Tickets = new[]
    {
        new TicketStatus(
            "123",
            "Aster VPN connection issue",
            "In progress",
            "The test support team is investigating the VPN connection.",
            true),
        new TicketStatus(
            "124",
            "Orion guest Wi-Fi access",
            "Waiting for requester",
            "The test support team needs the test room name.",
            true),
        new TicketStatus(
            "125",
            "Demo printer unavailable",
            "Resolved",
            "The demo printer is available again.",
            true)
    }.ToFrozenDictionary(ticket => ticket.TicketId, StringComparer.Ordinal);

    [Function("GetTicketStatus")]
    public IActionResult Run(
        [HttpTrigger(AuthorizationLevel.Function, "get", Route = "tickets/{ticketId?}")]
        HttpRequest request,
        string? ticketId)
    {
        request.HttpContext.Response.Headers.CacheControl = "no-store";
        var id = ticketId?.Trim();

        if (id is null || !TicketIdPattern().IsMatch(id))
        {
            logger.LogWarning("Ticket lookup rejected: invalid ticket ID format.");
            return new BadRequestObjectResult(new ApiError(
                "invalid_ticket_id",
                "Use a three-digit synthetic ticket ID such as 123."));
        }

        if (!Tickets.TryGetValue(id, out var ticket))
        {
            logger.LogInformation("Ticket lookup completed: synthetic ticket not found.");
            return new NotFoundObjectResult(new ApiError(
                "ticket_not_found",
                "No synthetic ticket was found with that ID."));
        }

        logger.LogInformation("Ticket lookup completed: synthetic ticket found.");
        return new OkObjectResult(ticket);
    }

    [Function("LookupTicket")]
    public IActionResult Lookup(
        [HttpTrigger(AuthorizationLevel.Function, "get", Route = "ticket-lookups/{ticketId?}")]
        HttpRequest request,
        string? ticketId)
    {
        // Foundry aborts tool execution on HTTP 404; absence is a normal lookup outcome.
        return Run(request, ticketId) switch
        {
            OkObjectResult { Value: TicketStatus ticket } =>
                new OkObjectResult(new TicketLookupResponse(true, ticket)),
            NotFoundObjectResult => new OkObjectResult(new TicketLookupResponse(false, null)),
            var error => error
        };
    }

    [GeneratedRegex(@"\A[0-9]{3}\z", RegexOptions.CultureInvariant)]
    private static partial Regex TicketIdPattern();
}

public sealed record TicketStatus(
    [property: JsonPropertyName("ticketId")] string TicketId,
    [property: JsonPropertyName("title")] string Title,
    [property: JsonPropertyName("status")] string Status,
    [property: JsonPropertyName("summary")] string Summary,
    [property: JsonPropertyName("isSynthetic")] bool IsSynthetic);

public sealed record ApiError(
    [property: JsonPropertyName("code")] string Code,
    [property: JsonPropertyName("message")] string Message);

/// <summary>A completed ticket lookup, distinguishing absence from service failure.</summary>
public sealed record TicketLookupResponse(
    [property: JsonPropertyName("found")] bool Found,
    [property: JsonPropertyName("ticket")] TicketStatus? Ticket);
