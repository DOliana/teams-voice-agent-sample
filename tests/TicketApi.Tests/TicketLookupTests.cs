using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;

namespace TicketApi.Tests;

public sealed class TicketLookupTests
{
    [Theory]
    [InlineData("123", "In progress")]
    [InlineData(" 124 ", "Waiting for requester")]
    [InlineData("125", "Resolved")]
    public void Known_ticket_returns_its_synthetic_status(string id, string expectedStatus)
    {
        var request = new DefaultHttpContext().Request;
        var result = new TicketLookup(NullLogger<TicketLookup>.Instance).Run(request, id);

        var response = Assert.IsType<OkObjectResult>(result);
        var ticket = Assert.IsType<TicketStatus>(response.Value);
        Assert.Equal(id.Trim(), ticket.TicketId);
        Assert.Equal(expectedStatus, ticket.Status);
        Assert.True(ticket.IsSynthetic);
        Assert.Equal("no-store", request.HttpContext.Response.Headers.CacheControl.ToString());
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("12")]
    [InlineData("1234")]
    [InlineData("123\n124")]
    [InlineData("\u0661\u0662\u0663")]
    [InlineData("TEST-1001")]
    [InlineData("../../secrets")]
    public void Malformed_id_returns_actionable_bad_request(string? id)
    {
        var result = new TicketLookup(NullLogger<TicketLookup>.Instance)
            .Run(new DefaultHttpContext().Request, id);

        var response = Assert.IsType<BadRequestObjectResult>(result);
        var error = Assert.IsType<ApiError>(response.Value);
        Assert.Equal("invalid_ticket_id", error.Code);
        Assert.Contains("123", error.Message);
    }

    [Fact]
    public void Unknown_ticket_returns_not_found_not_a_made_up_status()
    {
        var result = new TicketLookup(NullLogger<TicketLookup>.Instance)
            .Run(new DefaultHttpContext().Request, "999");

        var response = Assert.IsType<NotFoundObjectResult>(result);
        var error = Assert.IsType<ApiError>(response.Value);
        Assert.Equal("ticket_not_found", error.Code);
    }

    [Theory]
    [InlineData("123", "In progress")]
    [InlineData(" 124 ", "Waiting for requester")]
    public void Foundry_lookup_wraps_the_actual_ticket(string id, string expectedStatus)
    {
        var request = new DefaultHttpContext().Request;
        var result = new TicketLookup(NullLogger<TicketLookup>.Instance).Lookup(request, id);

        var lookup = Assert.IsType<TicketLookupResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.True(lookup.Found);
        Assert.NotNull(lookup.Ticket);
        Assert.Equal(id.Trim(), lookup.Ticket.TicketId);
        Assert.Equal(expectedStatus, lookup.Ticket.Status);
        Assert.Equal("no-store", request.HttpContext.Response.Headers.CacheControl.ToString());
    }

    [Fact]
    public void Foundry_lookup_reports_absence_without_aborting_the_tool()
    {
        var request = new DefaultHttpContext().Request;
        var result = new TicketLookup(NullLogger<TicketLookup>.Instance).Lookup(request, "999");

        var lookup = Assert.IsType<TicketLookupResponse>(Assert.IsType<OkObjectResult>(result).Value);
        Assert.False(lookup.Found);
        Assert.Null(lookup.Ticket);
        Assert.Equal("no-store", request.HttpContext.Response.Headers.CacheControl.ToString());
    }

    [Theory]
    [InlineData(null)]
    [InlineData("12")]
    [InlineData("\u0661\u0662\u0663")]
    public void Foundry_lookup_preserves_invalid_input_errors(string? id)
    {
        var result = new TicketLookup(NullLogger<TicketLookup>.Instance)
            .Lookup(new DefaultHttpContext().Request, id);

        var error = Assert.IsType<ApiError>(Assert.IsType<BadRequestObjectResult>(result).Value);
        Assert.Equal("invalid_ticket_id", error.Code);
    }
}
